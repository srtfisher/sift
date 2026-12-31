<?php

declare(strict_types=1);

namespace App\Support;

use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\AcceptHeader;

/**
 * Picks HTML or Markdown from a request's Accept header, as described at acceptmarkdown.com.
 */
enum NegotiatedType
{
    case Html;
    case Markdown;

    /** Null when the client accepts neither. */
    public static function for(Request $request): ?self
    {
        $header = trim((string) $request->headers->get('Accept'));
        if ($header === '') {
            return self::Html;
        }

        $accept = AcceptHeader::fromString($header);
        $html = $accept->get('text/html');
        $markdown = $accept->get('text/markdown');
        $htmlQuality = $html?->getQuality() ?? 0.0;
        $markdownQuality = $markdown?->getQuality() ?? 0.0;
        if ($htmlQuality <= 0 && $markdownQuality <= 0) {
            return null;
        }
        if ($htmlQuality !== $markdownQuality) {
            return $markdownQuality > $htmlQuality ? self::Markdown : self::Html;
        }

        // On a tie Markdown has to be asked for by name, so a browser's or curl's wildcard gets HTML.
        if ($markdown === null || strtolower($markdown->getValue()) !== 'text/markdown') {
            return self::Html;
        }
        $htmlNamedFirst = strtolower((string) $html?->getValue()) === 'text/html' && $html?->getIndex() < $markdown->getIndex();

        return $htmlNamedFirst ? self::Html : self::Markdown;
    }
}
