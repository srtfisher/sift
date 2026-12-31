<?php

declare(strict_types=1);

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

class SecurityHeaders
{
    private const POLICY = "default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self'; "
        ."img-src 'self' data:; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'";

    /**
     * @param  Closure(Request): Response  $next
     */
    public function handle(Request $request, Closure $next): Response
    {
        $response = $next($request);

        // Other sites never learn where a visitor came from. Our own API still does, which
        // is how Sanctum tells that a request comes from these pages.
        $response->headers->set('Referrer-Policy', 'same-origin');
        $response->headers->set('X-Content-Type-Options', 'nosniff');
        if ($request->isSecure()) {
            $response->headers->set('Strict-Transport-Security', 'max-age=31536000; includeSubDomains');
        }
        if (! config('sift.marketing') || ! $request->routeIs('home', 'site.*')) {
            $response->headers->set('X-Robots-Tag', 'noindex');
        }

        // The Vite dev server injects inline scripts and serves from another origin.
        if (! app()->environment('local')) {
            // Approving an AI app ends by sending the browser to that app's own address.
            $policy = $request->routeIs('passport.authorizations.*')
                ? str_replace("form-action 'self'", "form-action 'self' https:", self::POLICY)
                : self::POLICY;
            $response->headers->set('Content-Security-Policy', $policy);
        }

        return $response;
    }
}
