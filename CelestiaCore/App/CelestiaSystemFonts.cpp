// Copyright (C) 2026-present, Celestia Development Team
// SPDX-License-Identifier: GPL-2.0-or-later

#include "CelestiaSystemFonts.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <limits>
#include <type_traits>
#include <unordered_map>
#include <utility>

#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <CoreText/CoreText.h>

#include <celttf/fontprovider.h>
#include <celutil/includeicu.h>
#include <celutil/logger.h>
#include <celutil/unicode.h>

namespace
{
namespace font = celestia::font;
using celestia::util::GetLogger;

struct Release
{
    void operator()(CFTypeRef value) const { CFRelease(value); }
};

template<class T>
using Owned = std::unique_ptr<std::remove_pointer_t<T>, Release>;

Owned<CFStringRef> makeString(std::u16string_view text)
{
    return Owned<CFStringRef>(CFStringCreateWithCharacters(kCFAllocatorDefault,
        reinterpret_cast<const UniChar*>(text.data()), static_cast<CFIndex>(text.size())));
}

Owned<CFStringRef> makeString(const std::string& text)
{
    return Owned<CFStringRef>(CFStringCreateWithBytes(kCFAllocatorDefault,
        reinterpret_cast<const UInt8*>(text.data()), static_cast<CFIndex>(text.size()),
        kCFStringEncodingUTF8, false));
}

struct Face final : font::Face
{
    explicit Face(CTFontRef value) : value(value) {}
    Owned<CTFontRef> value;
};

struct Glyph
{
    std::shared_ptr<Face> face;
    CGGlyph index{};
    float advance{};
};

class Session final : public font::Session
{
public:
    explicit Session(font::Request request) :
        request(std::move(request)), bidi(ubidi_open(), ubidi_close)
    {
    }

    bool initialize()
    {
        if (!bidi || !std::isfinite(request.pixelSize) || request.pixelSize <= 0
            || request.pixelSize > 1024 || request.collectionIndex < 0)
        {
            GetLogger()->error("Invalid CoreText font request\n");
            return false;
        }
        if (!request.locale.empty())
        {
            language = makeString(request.locale);
            if (!language)
            {
                GetLogger()->error("Invalid UTF-8 CoreText font locale\n");
                return false;
            }
        }
        Owned<CTFontRef> value;
        if (request.path.empty())
        {
            value.reset(CTFontCreateUIFontForLanguage(request.bold ? kCTFontUIFontEmphasizedSystem
                : kCTFontUIFontSystem, request.pixelSize, language.get()));
        }
        else
        {
            auto path = request.path.string();
            Owned<CFURLRef> url(CFURLCreateFromFileSystemRepresentation(kCFAllocatorDefault,
                reinterpret_cast<const UInt8*>(path.data()), path.size(), false));
            Owned<CFArrayRef> descriptors(url ? CTFontManagerCreateFontDescriptorsFromURL(url.get()) : nullptr);
            if (!descriptors || request.collectionIndex >= CFArrayGetCount(descriptors.get()))
            {
                GetLogger()->error("Could not read CoreText font file: {}\n", path);
                return false;
            }
            auto descriptor = static_cast<CTFontDescriptorRef>(
                CFArrayGetValueAtIndex(descriptors.get(), request.collectionIndex));
            value.reset(CTFontCreateWithFontDescriptor(descriptor, request.pixelSize, nullptr));
            if (value && request.bold)
                value.reset(CTFontCreateCopyWithSymbolicTraits(value.get(), request.pixelSize,
                    nullptr, kCTFontBoldTrait, kCTFontBoldTrait));
        }
        if (!value)
        {
            GetLogger()->error("Could not create CoreText font\n");
            return false;
        }
        primary = intern(std::move(value));
        return true;
    }

    font::Metrics metrics() const override
    {
        return {static_cast<float>(CTFontGetAscent(primary->value.get())),
                static_cast<float>(CTFontGetDescent(primary->value.get()))};
    }

    bool shape(std::u16string_view text, font::Layout& output) override
    {
        output = {};
        if (text.empty())
            return true;
        if (text.size() > static_cast<std::size_t>(std::numeric_limits<std::int32_t>::max()))
        {
            GetLogger()->error("CoreText font input exceeds ICU limits\n");
            return false;
        }
        bool plain = request.direction != font::Direction::RightToLeft
            && std::all_of(text.begin(), text.end(), [](char16_t ch) { return ch >= 0x20 && ch <= 0x7e; });
        if (!plain)
        {
            using celestia::util::ApplyBidiAndShaping;
            using celestia::util::ConversionOption;
            if (request.direction == font::Direction::Auto)
            {
                if (!ApplyBidiAndShaping(text, visual,
                    ConversionOption::ArabicShaping | ConversionOption::BidiReordering))
                {
                    GetLogger()->error("CoreText font ICU conversion failed\n");
                    return false;
                }
            }
            else
            {
                if (!ApplyBidiAndShaping(text, arabic, ConversionOption::ArabicShaping))
                {
                    GetLogger()->error("CoreText font ICU Arabic conversion failed\n");
                    return false;
                }
                UErrorCode error = U_ZERO_ERROR;
                ubidi_setPara(bidi.get(), arabic.data(), static_cast<std::int32_t>(arabic.size()),
                    request.direction == font::Direction::RightToLeft ? UBIDI_RTL : UBIDI_LTR,
                    nullptr, &error);
                if (U_FAILURE(error))
                {
                    GetLogger()->error("CoreText font ICU paragraph failed: {}\n", u_errorName(error));
                    return false;
                }
                visual.resize(arabic.size());
                auto length = ubidi_writeReordered(bidi.get(), visual.data(),
                    static_cast<std::int32_t>(visual.size()),
                    UBIDI_DO_MIRRORING | UBIDI_REMOVE_BIDI_CONTROLS, &error);
                if (U_FAILURE(error))
                {
                    GetLogger()->error("CoreText font ICU reordering failed: {}\n", u_errorName(error));
                    return false;
                }
                visual.resize(length);
            }
            text = visual;
        }
        output.glyphs.reserve(text.size());
        for (std::int32_t offset = 0; offset < static_cast<std::int32_t>(text.size());)
        {
            auto start = offset;
            UChar32 scalar;
            U16_NEXT(text.data(), offset, static_cast<std::int32_t>(text.size()), scalar);
            if (U_IS_SURROGATE(scalar))
            {
                GetLogger()->error("Invalid UTF-16 in CoreText font input\n");
                return false;
            }
            auto glyph = getGlyph(scalar, text.substr(start, offset - start));
            if (!glyph)
                return false;
            output.glyphs.push_back({glyph->face, glyph->index, output.advance, 0.0f});
            output.advance += glyph->advance;
        }
        return true;
    }

    bool rasterize(std::span<const font::Glyph> glyphs, std::vector<font::Bitmap>& output) override
    {
        output.clear();
        output.reserve(glyphs.size());
        for (const auto& glyph : glyphs)
        {
            const auto& face = static_cast<const Face&>(*glyph.face);
            auto index = static_cast<CGGlyph>(glyph.index);
            CGRect bounds;
            CTFontGetBoundingRectsForGlyphs(face.value.get(), kCTFontOrientationHorizontal,
                &index, &bounds, 1);
            font::Bitmap bitmap;
            if (CGRectIsEmpty(bounds))
            {
                output.push_back(std::move(bitmap));
                continue;
            }
            auto left = std::floor(CGRectGetMinX(bounds)) - 1;
            auto top = std::ceil(CGRectGetMaxY(bounds)) + 1;
            auto bottom = std::floor(CGRectGetMinY(bounds)) - 1;
            auto right = std::ceil(CGRectGetMaxX(bounds)) + 1;
            auto width = right - left;
            auto height = top - bottom;
            if (!std::isfinite(left) || !std::isfinite(top)
                || !std::isfinite(right) || !std::isfinite(bottom)
                || left < std::numeric_limits<int>::min() || right > std::numeric_limits<int>::max()
                || bottom < std::numeric_limits<int>::min() || top > std::numeric_limits<int>::max()
                || width <= 0 || height <= 0 || width > 2046 || height > 2046)
            {
                GetLogger()->error("Invalid CoreText glyph bounds\n");
                return false;
            }
            bitmap.left = static_cast<int>(left);
            bitmap.top = static_cast<int>(top);
            bitmap.width = static_cast<int>(width);
            bitmap.height = static_cast<int>(height);
            bitmap.alpha.resize(static_cast<std::size_t>(bitmap.width) * bitmap.height);
            Owned<CGContextRef> context(CGBitmapContextCreate(bitmap.alpha.data(), bitmap.width,
                bitmap.height, 8, bitmap.width, nullptr, kCGImageAlphaOnly));
            if (!context)
            {
                GetLogger()->error("Could not create CoreText glyph bitmap context\n");
                return false;
            }
            CGContextSetShouldAntialias(context.get(), true);
            CGContextSetShouldSmoothFonts(context.get(), false);
            CGContextSetShouldSubpixelPositionFonts(context.get(), false);
            CGContextSetShouldSubpixelQuantizeFonts(context.get(), false);
            CGContextSetTextMatrix(context.get(), CGAffineTransformIdentity);
            CGContextSetGrayFillColor(context.get(), 1, 1);
            CGPoint point{-left, -bottom};
            CTFontDrawGlyphs(face.value.get(), &index, &point, 1, context.get());
            output.push_back(std::move(bitmap));
        }
        return true;
    }

private:
    std::shared_ptr<Face> intern(Owned<CTFontRef> value)
    {
        for (const auto& face : faces)
            if (CFEqual(face->value.get(), value.get()))
                return face;
        auto face = std::make_shared<Face>(value.release());
        faces.push_back(face);
        return face;
    }

    const Glyph* getGlyph(UChar32 scalar, std::u16string_view character)
    {
        Glyph* cached;
        if (scalar < static_cast<UChar32>(ascii.size()))
            cached = &ascii[scalar];
        else
        {
            auto found = fallback.find(scalar);
            if (found != fallback.end() && found->second.face)
                return &found->second;
            if (fallback.size() >= 16384)
                fallback.clear();
            cached = &fallback[scalar];
        }
        if (cached->face)
            return cached;
        auto face = primary;
        std::array<CGGlyph, 2> indices{};
        CTFontGetGlyphsForCharacters(face->value.get(),
            reinterpret_cast<const UniChar*>(character.data()), indices.data(), character.size());
        if (indices[0] == 0)
        {
            auto string = makeString(character);
            Owned<CTFontRef> matched(string ? CTFontCreateForStringWithLanguage(primary->value.get(),
                string.get(), CFRangeMake(0, character.size()), language.get()) : nullptr);
            if (!matched)
            {
                GetLogger()->error("CoreText fallback failed for U+{:04X}\n", scalar);
                return nullptr;
            }
            face = intern(std::move(matched));
            CTFontGetGlyphsForCharacters(face->value.get(),
                reinterpret_cast<const UniChar*>(character.data()), indices.data(), character.size());
        }
        if (indices[0] == 0)
            GetLogger()->warn("No CoreText glyph for U+{:04X}; rendering .notdef\n", scalar);
        CGSize advance;
        CTFontGetAdvancesForGlyphs(face->value.get(), kCTFontOrientationHorizontal,
            indices.data(), &advance, 1);
        *cached = {std::move(face), indices[0], static_cast<float>(std::floor(advance.width))};
        return cached;
    }

    font::Request request;
    std::unique_ptr<UBiDi, decltype(&ubidi_close)> bidi;
    Owned<CFStringRef> language;
    std::shared_ptr<Face> primary;
    std::vector<std::shared_ptr<Face>> faces;
    std::array<Glyph, 128> ascii;
    std::unordered_map<UChar32, Glyph> fallback;
    std::u16string arabic;
    std::u16string visual;
};

class Provider final : public font::Provider
{
public:
    std::unique_ptr<font::Session> create(const font::Request& request) override
    {
        auto result = std::make_unique<Session>(request);
        return result->initialize() ? std::move(result) : nullptr;
    }
};
}

std::shared_ptr<celestia::font::Provider> createCoreTextFontProvider()
{
    return std::make_shared<Provider>();
}
