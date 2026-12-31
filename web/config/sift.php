<?php

declare(strict_types=1);

return [

    // Serve the marketing pages at "/". Off for a self-hosted server, which shows sign-in instead.
    'marketing' => (bool) env('SIFT_MARKETING', false),

    // Who may create an account: "open" is anyone, "token" is anyone who knows
    // SIFT_SIGNUP_TOKEN, "closed" is nobody. Existing accounts and the allowlist can always sign in.
    'signups' => env('SIFT_SIGNUPS', 'token'),

    'signup_token' => env('SIFT_SIGNUP_TOKEN'),

    'allowlist' => array_values(array_filter(array_map(
        static fn (string $email): string => strtolower(trim($email)),
        explode(',', (string) env('SIFT_ALLOWLIST', '')),
    ))),

    'login_link_minutes' => 15,

    'device_code_minutes' => 5,

    // The most sealed data one account may store.
    'account_bytes' => 500 * 1024 * 1024,

    // The most public links one account may have at once.
    'account_shares' => 200,

    // Addresses of the proxies in front of the app, comma-separated, or "*" when it is only
    // reachable through one. Needed for rate limits and HTTPS detection behind a load balancer.
    'trusted_proxies' => env('TRUSTED_PROXIES'),

    // The server's secret key for AI apps: base64 of 32 random bytes. With none set, AI apps
    // are off. Keep it out of the database and its backups; it is what lets this server read
    // the notes of an account that connected an AI app, and nothing else can.
    'ai_secret_key' => env('SIFT_AI_SECRET_KEY'),

];
