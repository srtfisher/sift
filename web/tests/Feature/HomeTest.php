<?php

declare(strict_types=1);

use Inertia\Testing\AssertableInertia;

test('the home page renders the entry page for guests', function () {
    $this->get('/')
        ->assertOk()
        ->assertInertia(fn (AssertableInertia $page) => $page->component('Entry'));
});

test('every response carries the security headers', function () {
    $response = $this->get('/');

    $response->assertHeader('Referrer-Policy', 'no-referrer');
    $response->assertHeader('X-Content-Type-Options', 'nosniff');
    $response->assertHeader('X-Robots-Tag', 'noindex');

    $policy = (string) $response->headers->get('Content-Security-Policy');
    expect($policy)
        ->toContain("default-src 'self'")
        ->toContain("script-src 'self' 'wasm-unsafe-eval'")
        ->toContain("frame-ancestors 'none'")
        ->not->toContain('unsafe-inline')
        ->not->toContain('http');
});
