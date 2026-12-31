<?php

declare(strict_types=1);

return [

    // "open" lets any address create an account. "closed" limits sign-in links
    // to existing accounts and the allowlist.
    'signups' => env('SIFT_SIGNUPS', 'open'),

    'allowlist' => array_values(array_filter(array_map(
        static fn (string $email): string => strtolower(trim($email)),
        explode(',', (string) env('SIFT_ALLOWLIST', '')),
    ))),

    'login_link_minutes' => 15,

];
