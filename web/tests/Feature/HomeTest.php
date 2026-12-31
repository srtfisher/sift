<?php

declare(strict_types=1);

use App\Models\User;
use Inertia\Testing\AssertableInertia;

test('the homepage is the marketing page and can be indexed', function () {
    $response = $this->get('/');

    $response->assertOk()->assertSee('Get Sift for Mac');
    expect($response->headers->has('X-Robots-Tag'))->toBeFalse()
        ->and($response->headers->get('Content-Security-Policy'))->toContain("default-src 'self'");
});

test('the homepage offers sign-in here, though the copy served elsewhere does not', function () {
    $this->get('/')->assertSee('<a href="/login">Sign in</a>', false);

    expect((string) file_get_contents(resource_path('site/index.html')))->not->toContain('/login');
});

test('a signed-in visitor still sees the marketing homepage', function () {
    $this->actingAs(User::factory()->create())->get('/')->assertOk()->assertSee('Get Sift for Mac');
});

test('the changelog is served', function () {
    $response = $this->get('/changelog');

    $response->assertOk()->assertSee('scripts/build-changelog.mjs', false);
    expect($response->headers->has('X-Robots-Tag'))->toBeFalse();
});

test('an unknown page shows the marketing not-found page', function () {
    $this->get('/no-such-page')->assertNotFound()->assertSee('This page left the call.');
});

test('an unknown API address answers in JSON', function () {
    $this->getJson('/api/v1/no-such-thing')->assertNotFound()->assertJsonStructure(['message']);
});

test('the sign-in page renders for guests', function () {
    $this->get('/login')
        ->assertOk()
        ->assertInertia(fn (AssertableInertia $page) => $page->component('Entry'));
});

test('a signed-in visitor is sent from sign-in to their notes', function () {
    $this->actingAs(User::factory()->create())->get('/login')->assertRedirect('/notes');
});

test('the notes page needs sign-in', function () {
    $this->get('/notes')->assertRedirect('/login');
});

test('the notes page renders for a signed-in visitor', function () {
    $this->actingAs(User::factory()->create())->get('/notes')
        ->assertOk()
        ->assertInertia(fn (AssertableInertia $page) => $page->component('Library'));
});

test('app pages carry the security headers and are not indexed', function () {
    $response = $this->get('/login');

    $response->assertHeader('Referrer-Policy', 'same-origin');
    $response->assertHeader('X-Content-Type-Options', 'nosniff');
    $response->assertHeader('X-Robots-Tag', 'noindex');

    expect((string) $response->headers->get('Content-Security-Policy'))
        ->toContain("default-src 'self'")
        ->toContain("script-src 'self' 'wasm-unsafe-eval'")
        ->toContain("frame-ancestors 'none'")
        ->not->toContain('unsafe-inline')
        ->not->toContain('http');
});

test('the copy of the marketing pages matches site/', function () {
    $site = base_path('../site');
    if (! is_dir($site)) {
        $this->markTestSkipped('The marketing source is not part of this checkout.');
    }

    $copies = [
        'index.html' => resource_path('site/index.html'),
        'changelog.html' => resource_path('site/changelog.html'),
        '404.html' => resource_path('site/404.html'),
    ];
    foreach (['*.js', 'style.css', 'llms.txt', 'robots.txt', 'sitemap.xml', 'images/*', 'fonts/*'] as $pattern) {
        foreach ((array) glob("{$site}/{$pattern}") as $file) {
            $relative = substr((string) $file, strlen($site) + 1);
            $copies[$relative] = public_path($relative);
        }
    }

    foreach ($copies as $relative => $copy) {
        expect(is_file($copy) && hash_file('sha256', $copy) === hash_file('sha256', "{$site}/{$relative}"))
            ->toBeTrue("{$relative} is out of date. Run scripts/sync-site.sh.");
    }
});
