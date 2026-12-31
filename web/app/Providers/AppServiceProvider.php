<?php

declare(strict_types=1);

namespace App\Providers;

use App\Ai\ServerKey;
use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Http\Middleware\TrustProxies;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\ServiceProvider;
use Inertia\Inertia;
use Laravel\Passport\Client;
use Laravel\Passport\Passport;
use Symfony\Component\HttpFoundation\Response;

class AppServiceProvider extends ServiceProvider
{
    public function boot(): void
    {
        // Set here, where settings are loaded, so it still works when the config is cached.
        $proxies = config('sift.trusted_proxies');
        if (is_string($proxies) && $proxies !== '') {
            TrustProxies::at($proxies === '*' ? '*' : array_map('trim', explode(',', $proxies)));
        }

        // An AI app is approved on our own page, which asks for the passphrase and hands
        // the server a sealed copy of the account's key before the approval goes through.
        Passport::authorizationView(function (array $parameters): Response {
            $client = $parameters['client'];
            $request = $parameters['request'];
            assert($client instanceof Client && $request instanceof Request);

            return Inertia::render('ApproveAiApp', [
                'client' => ['id' => $client->getKey(), 'name' => $client->name],
                'authToken' => $parameters['authToken'],
                'state' => $request->input('state'),
                'serverKey' => ServerKey::publicKey(),
                'csrf' => csrf_token(),
            ])->toResponse($request);
        });

        RateLimiter::for('api', fn (Request $request) => Limit::perMinute(600)->by((string) ($request->user()?->getAuthIdentifier() ?? $request->ip())));
        RateLimiter::for('login-links', fn (Request $request) => Limit::perHour(20)->by((string) $request->ip()));
    }
}
