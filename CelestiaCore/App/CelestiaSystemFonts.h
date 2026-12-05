// Copyright (C) 2026-present, Celestia Development Team
// SPDX-License-Identifier: GPL-2.0-or-later

#pragma once

#include <memory>

namespace celestia::font { class Provider; }

std::shared_ptr<celestia::font::Provider> createCoreTextFontProvider();
