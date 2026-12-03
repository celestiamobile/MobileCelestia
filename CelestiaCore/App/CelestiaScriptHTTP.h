// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <celscript/common/httprequest.h>

std::unique_ptr<celestia::scripts::HttpRequest>
CelestiaCreateScriptHTTPRequest(const celestia::scripts::HttpRequestOptions& options);
