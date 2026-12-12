// SPDX-License-Identifier: GPL-2.0-or-later

#include "CelestiaScriptHTTP.h"
#include <celscript/common/httpdownload.h>
#include <cassert>
#include <filesystem>
#include <fstream>
#include <thread>

using namespace celestia::scripts;
using namespace std::chrono_literals;
namespace fs = std::filesystem;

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

static void checkDownloads(const std::string& base, const fs::path& directory)
{
    auto target = directory / "célestia.bin";
    auto contents = [&] {
        std::ifstream in(target, std::ios::binary);
        assert(in);
        return std::string(std::istreambuf_iterator<char>(in), {});
    };
    auto hasStagingFile = [&](bool requireData = false) {
        for (const auto& entry : fs::directory_iterator(directory))
            if (entry.path() != target && (!requireData || entry.file_size() > 0)) return true;
        return false;
    };
    std::ofstream(target) << "original";
    HttpRequestOptions options;
    options.url = base + "/download";
    assert(!fetch(options).error.empty()); // Larger than the in-memory limit.
    options.saveTo = target.string();
    {
        auto r = fetch(options);
        assert(r.status == 200 && r.error.empty() && r.body.empty() && r.download);
        assert(r.download->size() == 2 * 1024 * 1024 && contents() == "original");
    }
    assert(!hasStagingFile() && contents() == "original");
    {
        auto r = fetch(options);
        assert(r.download && r.download->commit());
        std::string expected;
        for (int i = 0; i < 8192; ++i)
            for (int b = 0; b < 256; ++b) expected.push_back(static_cast<char>(b));
        assert(contents() == expected && !hasStagingFile());
    }
    std::ofstream(target) << "original";
    options.url = base + "/missing";
    auto missing = fetch(options);
    assert(missing.status == 404 && missing.error.empty() && missing.body.empty() && !missing.download);
    assert(contents() == "original" && !hasStagingFile());
    options.url = base + "/chunked";
    {
        auto r = fetch(options);
        assert(r.status == 200 && r.error.empty() && r.body.empty() && r.download && r.download->commit());
        assert(contents() == "abc" && !hasStagingFile());
    }
    std::ofstream(target) << "original";
    for (auto path : {"/length/short", "/short-missing", "/transfer-gzip", "/gzip", "/unframed-oversized"}) {
        options.url = base + path;
        auto r = fetch(options);
        assert(r.status == 0 && !r.error.empty() && r.body.empty() && !r.download);
        assert(contents() == "original" && !hasStagingFile());
    }
    options.url = base + "/oversized";
    assert(fetch(options).error == "Invalid or oversized HTTP content length");
    assert(contents() == "original" && !hasStagingFile());
    options.url = base + "/partial-download";
    auto request = CelestiaCreateScriptHTTPRequest(options);
    assert(request);
    auto until = std::chrono::steady_clock::now() + 5s;
    while (!hasStagingFile(true) && std::chrono::steady_clock::now() < until)
        std::this_thread::sleep_for(2ms);
    assert(hasStagingFile(true) && contents() == "original");
    request->cancel();
    until = std::chrono::steady_clock::now() + 5s;
    while (hasStagingFile() && std::chrono::steady_clock::now() < until)
        std::this_thread::sleep_for(2ms);
    assert(!request->takeResponse() && !hasStagingFile() && contents() == "original");

    options.url = base + "/empty";
    auto empty = fetch(options);
    assert(empty.status == 204 && empty.download && empty.download->size() == 0);
    assert(contents() == "original" && empty.download->commit() && contents().empty());
    options.saveTo = (directory / "absent" / "out").string();
    assert(!fetch(options).error.empty());
}

int main(int argc, char **argv)
{
    assert(argc == 4);
    std::string base = argv[1];
    checkDownloads(base, argv[3]);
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
    assert(response.error.empty() && response.status == 200 && response.body == "abc");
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
