<?php

declare(strict_types=1);

namespace App\Http\Controllers;

use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Response;

/**
 * Serves the marketing pages, which are plain HTML files copied in from site/.
 * A self-hosted server leaves them off.
 */
class SiteController extends Controller
{
    public function home(): Response|RedirectResponse
    {
        if (! config('sift.marketing')) {
            return redirect()->route('login');
        }

        // The copy in site/ is also served on its own, where there is nothing to sign in to,
        // so the link is added here.
        $page = self::page('index.html');
        $page->setContent(str_replace(
            "<a href=\"#get\">Get Sift</a>\n  </nav>",
            "<a href=\"#get\">Get Sift</a>\n    <a href=\"/login\">Sign in</a>\n  </nav>",
            (string) $page->getContent(),
        ));

        return $page;
    }

    public function changelog(): Response
    {
        abort_unless((bool) config('sift.marketing'), 404);

        return self::page('changelog.html');
    }

    public static function page(string $file, int $status = 200): Response
    {
        return response((string) file_get_contents(resource_path('site/'.$file)), $status)
            ->header('Content-Type', 'text/html; charset=utf-8')
            ->header('Cache-Control', 'public, max-age=300');
    }
}
