// SPDX-License-Identifier: GPL-2.0-or-later

#import <Foundation/Foundation.h>
#include "CelestiaScriptHTTP.h"

#include <celscript/common/httpdownload.h>

#include <algorithm>
#include <charconv>
#include <future>

using namespace celestia::scripts;

namespace {

dispatch_semaphore_t sessionSlots()
{
    static dispatch_semaphore_t slots = dispatch_semaphore_create(32);
    return slots;
}

bool allowedURL(NSURL *url)
{
    NSURLComponents *parts = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:YES];
    NSString *scheme = parts.scheme.lowercaseString;
    return ([scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"])
        && parts.host.length != 0 && !parts.percentEncodedUser && !parts.percentEncodedPassword
        && (parts.rangeOfPort.location == NSNotFound
            || (parts.port.unsignedLongLongValue > 0 && parts.port.unsignedLongLongValue <= 65535));
}

NSNumber *effectivePort(NSURL *url)
{
    return url.port ?: ([url.scheme.lowercaseString isEqualToString:@"https"] ? @443 : @80);
}

bool sameOrigin(NSURL *a, NSURL *b)
{
    NSString *host = a.host;
    // Keep scoped IPv6 interface identifiers case-sensitive.
    bool sameHost = [host isEqualToString:b.host]
        || (![host containsString:@"%"] && [host.lowercaseString isEqualToString:b.host.lowercaseString]);
    return [a.scheme.lowercaseString isEqualToString:b.scheme.lowercaseString]
        && sameHost && [effectivePort(a) isEqualToNumber:effectivePort(b)];
}

// URLSession exposes parsed fields, possibly with repeated names coalesced.
// Validate redirect headers too, without retaining them in the final response.
bool readHeaders(NSHTTPURLResponse *http, HttpHeaders *output)
{
    NSDictionary *fields = http.allHeaderFields;
    if (fields.count > MaxHttpResponseHeaders) return false;
    size_t remaining = MaxHttpHeaderBytes;
    for (NSString *name in fields) {
        NSString *value = fields[name];
        NSUInteger n = [name lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        NSUInteger v = [value lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
        if (n > remaining || v > remaining - n) return false;
        remaining -= n + v;
        if (output)
            output->emplace_back(std::string(name.UTF8String, n), std::string(value.UTF8String, v));
    }
    return true;
}

class ScriptHttpRequest final : public HttpRequest
{
public:
    explicit ScriptHttpRequest(std::future<HttpResponse> response) : response(std::move(response)) {}
    ~ScriptHttpRequest() override { cancel(); }

    void start(NSURLSessionDataTask *dataTask)
    {
        task = dataTask;
        [task resume];
    }

    std::optional<HttpResponse> takeResponse() override
    {
        if (!task || !response.valid()
            || response.wait_for(std::chrono::seconds(0)) != std::future_status::ready)
            return std::nullopt;
        task = nil;
        return response.get();
    }

    void cancel() override
    {
        [task cancel];
        task = nil;
        response = {}; // Drop any finished but undelivered staging file.
    }

private:
    NSURLSessionDataTask *task = nil;
    std::future<HttpResponse> response;
};

} // namespace

// Each session uses a serial delegate queue. Only the completed result crosses
// back to the scripting thread; the delegate never references the Lua request.
@interface CelestiaScriptHTTPDelegate : NSObject <NSURLSessionDataDelegate> {
@public
    std::promise<HttpResponse> completion;
    dispatch_source_t deadline;
    std::chrono::steady_clock::time_point expires;
    size_t bodyLimit;
    size_t errorLimit;
    std::string saveTo;
    unsigned int redirectsLeft;
@private
    HttpResponse result;
    bool permitsBody;
    size_t receivedBytes;
    std::optional<size_t> expectedBytes;
}
@end

@implementation CelestiaScriptHTTPDelegate

- (instancetype)init
{
    self = [super init];
    if (self)
        result.error.reserve(64); // All delegate errors are literals shorter than this.
    return self;
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
    completionHandler:(void (^)(NSURLRequest *))follow
{
    if (!readHeaders(response, nullptr))
        result.error = "HTTP response headers exceed size limit";
    else if (!redirectsLeft || !allowedURL(request.URL) || !sameOrigin(response.URL, request.URL))
        result.error = "HTTP redirect not allowed";
    else if (![task.currentRequest.HTTPMethod isEqualToString:@"HEAD"]
             && ![request.HTTPMethod isEqualToString:task.currentRequest.HTTPMethod])
        result.error = "HTTP redirect would change the request method";
    if (!result.error.empty()) {
        follow(nil);
        [task cancel];
        return;
    }
    --redirectsLeft;
    // URLSession can remove explicit fields when proposing a GET for a 303.
    // This is the same origin: keep the script's original method and headers.
    NSMutableURLRequest *next = request.mutableCopy;
    next.HTTPMethod = task.originalRequest.HTTPMethod;
    NSDictionary *fields = task.originalRequest.allHTTPHeaderFields;
    for (NSString *name in fields)
        [next setValue:fields[name] forHTTPHeaderField:name];
    follow(next);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task
    didReceiveResponse:(NSURLResponse *)response
    completionHandler:(void (^)(NSURLSessionResponseDisposition))reply
{
    if (result.error.empty() && [response isKindOfClass:NSHTTPURLResponse.class]) {
        NSHTTPURLResponse *http = (NSHTTPURLResponse *)response;
        // URLSession decodes replacement parts into separate responses, not a byte stream.
        const NSInteger status = http.statusCode;
        bool head = [task.currentRequest.HTTPMethod isEqualToString:@"HEAD"];
        permitsBody = !head
            && status >= 200 && status != 204 && status != 205 && status != 304;
        NSString *encoding = [http valueForHTTPHeaderField:@"Content-Encoding"].lowercaseString;
        NSString *transfer = [[http valueForHTTPHeaderField:@"Transfer-Encoding"]
            stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet].lowercaseString;
        const bool allowedTransfer = transfer
            && ([transfer isEqualToString:@"chunked"] || [transfer isEqualToString:@"identity"]);
        if (result.status != 0 || (permitsBody && [http.MIMEType.lowercaseString isEqualToString:@"multipart/x-mixed-replace"]))
            result.error = "Multipart replacement responses are not supported";
        else if (permitsBody && encoding && ![encoding isEqualToString:@"identity"])
            result.error = "Unsupported HTTP content encoding";
        else if (!head && status == 205 && transfer)
            result.error = "Cannot verify HTTP transfer framing";
        else if (permitsBody && transfer && !allowedTransfer)
            result.error = "Unsupported HTTP transfer encoding";
        else {
            try {
                if (!readHeaders(http, &result.headers))
                    result.error = "HTTP response headers exceed size limit";
            } catch (const std::bad_alloc&) {
                result.error = "Out of memory";
            }
            if (!result.error.empty()) {
                reply(NSURLSessionResponseCancel);
                return;
            }
            NSString *length = [http valueForHTTPHeaderField:@"Content-Length"];
            if ((permitsBody || (!head && status == 205)) && length) {
                for (NSString *part in [length componentsSeparatedByString:@","]) {
                    NSString *trimmed = [part stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                    std::string_view text(trimmed.UTF8String, [trimmed lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
                    size_t n;
                    auto [end, ec] = std::from_chars(text.data(), text.data() + text.size(), n);
                    if (ec != std::errc{} || end != text.data() + text.size() || n > bodyLimit
                        || (!permitsBody && n != 0) || (expectedBytes && *expectedBytes != n)) {
                        result.error = "Invalid or oversized HTTP content length";
                        break;
                    }
                    expectedBytes = n;
                }
            }
            if (result.error.empty() && !saveTo.empty() && status >= 200 && status < 300) {
                try {
                    result.download = HttpDownload::create(saveTo);
                    if (!result.download)
                        result.error = "Cannot create HTTP download";
                } catch (const std::bad_alloc&) {
                    result.error = "Out of memory";
                }
            }
            if (result.error.empty()) {
                result.status = static_cast<int>(http.statusCode);
                reply(NSURLSessionResponseAllow);
                return;
            }
        }
    } else if (result.error.empty()) {
        result.error = "Not an HTTP response";
    }
    reply(NSURLSessionResponseCancel);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data
{
    if (!result.error.empty()) return;
    if (data.length && !permitsBody) {
        result.error = "Unexpected HTTP response body";
        [task cancel];
    } else if (data.length > bodyLimit - receivedBytes ||
               (expectedBytes && data.length > *expectedBytes - receivedBytes)) {
        result.error = "HTTP response body exceeds size limit";
        [task cancel];
    } else if (data.length) {
        receivedBytes += data.length;
        if (result.download) {
            if (!result.download->write(data.bytes, data.length)) {
                result.error = "Cannot write HTTP download";
                [task cancel];
            }
        } else if (saveTo.empty()) {
            try {
                result.body.append(static_cast<const char *>(data.bytes), data.length);
            } catch (const std::bad_alloc&) {
                result.error = "Out of memory";
                [task cancel];
            }
        }
    }
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
    didReceiveChallenge:(NSURLAuthenticationChallenge *)challenge
    completionHandler:(void (^)(NSURLSessionAuthChallengeDisposition, NSURLCredential *))reply
{
    if ([challenge.protectionSpace.authenticationMethod isEqual:NSURLAuthenticationMethodServerTrust]) {
        reply(NSURLSessionAuthChallengePerformDefaultHandling, nil);
    } else {
        // Even rejecting the protection space can replay a POST in URLSession.
        result.error = "HTTP authentication challenge not supported";
        reply(NSURLSessionAuthChallengeCancelAuthenticationChallenge, nil);
    }
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error
{
    dispatch_source_cancel(deadline);
    if (error && result.error.empty())
        result.error = "HTTP transport error";
    if (result.error.empty() && expectedBytes && receivedBytes != *expectedBytes)
        result.error = "Incomplete HTTP response body";
    if (result.error.empty() && result.download && !result.download->finish())
        result.error = "Cannot finish HTTP download";
    if (result.error.empty() && result.download && std::chrono::steady_clock::now() >= expires)
        result.error = "HTTP download timed out";
    if (!result.error.empty()) {
        if (result.error.size() > errorLimit) result.error.resize(errorLimit);
        result = { 0, {}, {}, std::move(result.error), {} };
    }
    completion.set_value(std::move(result));
    [session finishTasksAndInvalidate];
}

- (void)URLSession:(NSURLSession *)session didBecomeInvalidWithError:(NSError *)error
{
    dispatch_semaphore_signal(sessionSlots());
}
@end

std::unique_ptr<HttpRequest> CelestiaCreateScriptHTTPRequest(const HttpRequestOptions& options)
try
{
    @autoreleasepool {
        if (!options.maxResponseBytes) return nullptr; // No room to report a transport error.
        if (options.method == "CONNECT") return nullptr; // CELX cannot expose a tunnel.
        NSString *text = [[NSString alloc] initWithBytes:options.url.data() length:options.url.size()
                                                encoding:NSUTF8StringEncoding];
        NSURL *url = text ? [NSURL URLWithString:text] : nil;
        if (!url || !allowedURL(url)) return nullptr;
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
        NSTimeInterval timeoutSeconds = std::chrono::duration<double>(options.timeout).count();
        request.timeoutInterval = timeoutSeconds;
        [request setValue:@"identity" forHTTPHeaderField:@"Accept-Encoding"];
        NSString *method = @(options.method.c_str());
        request.HTTPMethod = method;
        if (![request.HTTPMethod isEqualToString:method]) return nullptr;
        if (!options.body.empty()) {
            if ([method isEqualToString:@"GET"] || [method isEqualToString:@"HEAD"]) return nullptr;
            request.HTTPBody = [NSData dataWithBytes:options.body.data() length:options.body.size()];
        }
        for (const auto& [name, value] : options.headers) {
            NSString *key = @(name.c_str());
            if (std::any_of(value.begin(), value.end(), [](unsigned char ch) { return ch >= 128; }))
                return nullptr; // Foundation does not preserve non-ASCII field bytes.
            NSString *field = @(value.c_str());
            // These fields are reserved by URL Loading System and may be overwritten.
            if (!field || [@[@"te", @"accept-encoding", @"authorization", @"connection", @"host", @"proxy-authenticate",
                              @"proxy-authorization", @"www-authenticate", @"content-length", @"transfer-encoding"]
                          containsObject:key.lowercaseString] || [request valueForHTTPHeaderField:key])
                return nullptr;
            [request setValue:field forHTTPHeaderField:key];
        }

        NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        config.URLCache = nil;
        config.HTTPCookieStorage = nil;
        config.HTTPShouldSetCookies = NO;
        config.URLCredentialStorage = nil;
        config.timeoutIntervalForRequest = timeoutSeconds;
        config.timeoutIntervalForResource = timeoutSeconds;
        CelestiaScriptHTTPDelegate *delegate = [CelestiaScriptHTTPDelegate new];
        delegate->expires = std::chrono::steady_clock::now() + options.timeout;
        delegate->saveTo = options.saveTo;
        delegate->bodyLimit = options.saveTo.empty() ? options.maxResponseBytes : MaxHttpDownloadBytes;
        delegate->errorLimit = options.maxResponseBytes;
        delegate->redirectsLeft = options.maxRedirects;
        auto handle = std::make_unique<ScriptHttpRequest>(delegate->completion.get_future());
        auto queue = dispatch_get_global_queue(QOS_CLASS_DEFAULT, 0);
        // Include sessions still draining after the script cancelled its handle.
        if (dispatch_semaphore_wait(sessionSlots(), DISPATCH_TIME_NOW) != 0) return nullptr;
        delegate->deadline = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
        if (!delegate->deadline) {
            dispatch_semaphore_signal(sessionSlots());
            return nullptr;
        }
        NSURLSession *session = [NSURLSession sessionWithConfiguration:config delegate:delegate delegateQueue:nil];
        NSURLSessionDataTask *task = [session dataTaskWithRequest:request];
        __weak NSURLSessionDataTask *weakTask = task;
        dispatch_source_set_event_handler(delegate->deadline, ^{ [weakTask cancel]; });
        dispatch_source_set_timer(delegate->deadline,
            dispatch_time(DISPATCH_TIME_NOW, std::chrono::duration_cast<std::chrono::nanoseconds>(options.timeout).count()),
            DISPATCH_TIME_FOREVER, 0);
        dispatch_activate(delegate->deadline);
        handle->start(task);
        return handle;
    }
}
catch (const std::bad_alloc&)
{
    return nullptr;
}
