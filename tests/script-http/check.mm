// SPDX-License-Identifier: GPL-2.0-or-later

#include "CelestiaScriptHTTP.h"
#include <cassert>
#include <thread>

using namespace celestia::scripts;
using namespace std::chrono_literals;

static HttpResponse fetch(const HttpRequestOptions& options)
{
    auto request = CelestiaCreateScriptHTTPRequest(options);
    assert(request);
    auto deadline = std::chrono::steady_clock::now() + 5s;
    while (std::chrono::steady_clock::now() < deadline) {
        if (auto result = request->takeResponse()) {
            assert(!request->takeResponse());
            return std::move(*result);
        }
        std::this_thread::sleep_for(2ms);
    }
    std::abort();
}

int main(int argc, char **argv)
{
    assert(argc == 3);
    std::string base = argv[1];
    HttpRequestOptions options;
    options.url = base + "/echo";
    options.method = "CONNECT";
    assert(!CelestiaCreateScriptHTTPRequest(options));
    options.method = "POST";
    options.body = std::string("A\0B", 3);
    options.headers = {{"X-Script", "echo"}};
    auto response = fetch(options);
    assert(response.error.empty() && response.status == 201 && response.body == options.body);
    options.url = base + "/post-303";
    response = fetch(options);
    assert(response.error == "HTTP redirect would change the request method");
    options.url = base + "/auth";
    response = fetch(options);
    assert(response.status == 0 && response.error == "HTTP authentication challenge not supported");
    options.headers = {{"X-East", "\xe6\x9d\xb1\xe4\xba\xac"}};
    assert(!CelestiaCreateScriptHTTPRequest(options));
    options = {};
    for (auto path : {"invalid", "conflict", "overflow", "short"}) {
        options.url = base + "/length/" + path;
        response = fetch(options);
        assert(!response.error.empty() && response.status == 0 && response.body.empty());
    }
    options.url = base + "/gzip";
    response = fetch(options);
    assert(response.error == "Unsupported HTTP content encoding" && response.body.empty());
    options.url = base + "/double-gzip";
    response = fetch(options);
    assert(response.error == "Unsupported HTTP content encoding" && response.body.empty());
    options.url = base + "/transfer-gzip";
    response = fetch(options);
    assert(!response.error.empty() && response.body.empty());
    options.url = base + "/chunked";
    response = fetch(options);
    assert(response.error == "Cannot verify HTTP transfer framing" && response.body.empty());
    options.url = base + "/interrupted-chunk";
    response = fetch(options);
    assert(response.error == "Cannot verify HTTP transfer framing" && response.body.empty());
    options.url = base + "/redirect";
    response = fetch(options);
    assert(response.status == 404 && response.error.empty() && response.body == "missing");
    options.url = std::string(argv[2]) + "/host-case";
    response = fetch(options);
    assert(response.status == 404 && response.error.empty() && response.body == "missing");
    options.url = base + "/redirect";
    options.maxRedirects = 0;
    assert(!fetch(options).error.empty());
    options = {};
    options.url = base + "/cross";
    options.headers = {{"X-Private", "not forwarded"}};
    assert(!fetch(options).error.empty());
    options = {};
    options.url = base + "/missing";
    options.maxResponseBytes = 3;
    response = fetch(options);
    assert(!response.error.empty() && response.error.size() <= options.maxResponseBytes && response.body.empty());
    options.maxResponseBytes = HttpRequestOptions{}.maxResponseBytes;
    options.url = base + "/headers";
    response = fetch(options);
    assert(!response.error.empty() && response.headers.empty());
    options.url = base + "/redirect-many-headers";
    response = fetch(options);
    assert(response.error == "HTTP response headers exceed size limit");
    options = {};
    options.url = base + "/mixed-replace";
    response = fetch(options);
    assert(response.error == "Multipart replacement responses are not supported");
    assert(response.status == 0 && response.headers.empty() && response.body.empty());
    options.method = "HEAD";
    options.headers = {{"Content-Type", "text/plain"}};
    options.url = base + "/redirect-head";
    response = fetch(options);
    assert(response.status == 200 && response.error.empty() && response.body.empty());
    options = {};
    options.url = base + "/invalid-205";
    response = fetch(options);
    assert(response.body.empty() && !response.error.empty());
    options.url = base + "/short-205";
    response = fetch(options);
    assert(response.body.empty() && !response.error.empty());
    options.timeout = 100ms;
    options.url = base + "/stalled-body";
    auto stalled = CelestiaCreateScriptHTTPRequest(options);
    assert(stalled);
    std::this_thread::sleep_for(600ms); // No Lua polling to enforce the deadline.
    auto timedOut = stalled->takeResponse();
    assert(timedOut && !timedOut->error.empty());
    options = {};
    options.url = base + "/slow";
    std::vector<std::unique_ptr<HttpRequest>> pending;
    for (int i = 0; i < 33; ++i) {
        auto handle = CelestiaCreateScriptHTTPRequest(options);
        if (!handle) break;
        pending.push_back(std::move(handle));
    }
    assert(!pending.empty() && pending.size() <= 32);
    pending.clear();
    auto until = std::chrono::steady_clock::now() + 5s;
    std::unique_ptr<HttpRequest> canceled;
    while (!canceled && std::chrono::steady_clock::now() < until) {
        canceled = CelestiaCreateScriptHTTPRequest(options);
        if (!canceled) std::this_thread::sleep_for(2ms);
    }
    assert(canceled);
    canceled->cancel();
    canceled->cancel();
    assert(!canceled->takeResponse());
    options.url = "https://user:pass@example.org/";
    assert(!CelestiaCreateScriptHTTPRequest(options));
    for (auto port : {"0", "65536", "18446744073709551616"}) {
        options.url = std::string("http://127.0.0.1:") + port + "/";
        assert(!CelestiaCreateScriptHTTPRequest(options));
    }
}
