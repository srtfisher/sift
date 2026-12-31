<?php

declare(strict_types=1);

namespace App\Actions;

use App\Mail\SignInLink;
use App\Models\LoginLink;
use App\Models\User;
use Illuminate\Support\Facades\Mail;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\Str;

class SendLoginLink
{
    private const PER_ADDRESS_PER_HOUR = 5;

    /**
     * Sends a link unless the address may not sign in or has asked too often.
     * Callers show the same result either way, so the reply reveals nothing about an address.
     */
    public function handle(string $email, ?string $intended, ?string $accessToken = null): void
    {
        if (! $this->maySignIn($email, $accessToken)) {
            return;
        }

        $key = 'login-link:'.$email;
        if (RateLimiter::tooManyAttempts($key, self::PER_ADDRESS_PER_HOUR)) {
            return;
        }
        RateLimiter::hit($key, 3600);

        $token = Str::random(64);
        LoginLink::create([
            'email' => $email,
            'token_hash' => hash('sha256', $token),
            'intended' => $intended,
            'expires_at' => now()->addMinutes((int) config('sift.login_link_minutes')),
        ]);

        Mail::to($email)->send(new SignInLink($token));
    }

    public static function tokenMatches(?string $accessToken): bool
    {
        $expected = config('sift.signup_token');

        return is_string($expected) && $expected !== '' && $accessToken !== null && hash_equals($expected, $accessToken);
    }

    private function maySignIn(string $email, ?string $accessToken): bool
    {
        return match (config('sift.signups')) {
            'open' => true,
            'token' => self::tokenMatches($accessToken),
            default => false,
        }
        || in_array($email, (array) config('sift.allowlist'), true)
        || User::where('email', $email)->exists();
    }
}
