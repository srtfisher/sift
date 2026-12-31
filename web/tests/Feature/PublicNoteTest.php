<?php

declare(strict_types=1);

use Illuminate\Testing\TestResponse;
use Inertia\Testing\AssertableInertia;

const PUBLIC_NOTE = '/s/cHVibGljLW5vdGUtMDAwMQ';

const PUBLIC_DOCUMENT = <<<'MARKDOWN'
# Northwind website launch

Wednesday, December 23, 2026 at 04:26 UTC · 32 min

The launch moves to Friday.

## Decisions

- Launch on Friday

MARKDOWN;

beforeEach(function () {
    syncingUser();
    $meeting = '5f0c1c5e-2f0b-4d5e-9b1a-000000000002';
    $this->withHeaders(['If-Match' => '*'])->putJson("/api/v1/items/{$meeting}/meta", ['sealed' => sealed(), 'generation' => 1])->assertOk();
    $this->putJson('/api/v1/shares/cHVibGljLW5vdGUtMDAwMQ', sharedCopy($meeting))->assertNoContent();
    auth()->forgetGuards();
    $this->flushHeaders();
});

function askFor(?string $accept, string $url = PUBLIC_NOTE): TestResponse
{
    // Laravel's test client sends a browser's Accept header unless told otherwise.
    return test()->call('GET', $url, server: ['HTTP_ACCEPT' => $accept]);
}

test('a shared note is Markdown at its own address when asked for', function () {
    $response = askFor('text/markdown')
        ->assertOk()
        ->assertHeader('Content-Type', 'text/markdown; charset=utf-8')
        ->assertHeader('X-Robots-Tag', 'noindex')
        ->assertHeader('Link', '<'.url(PUBLIC_NOTE).'>; rel="canonical"');

    expect($response->getContent())->toBe(PUBLIC_DOCUMENT)
        ->and($response->baseResponse->getVary())->toContain('Accept');
});

test('the .md address is Markdown whatever is asked for', function () {
    expect(askFor('text/html', PUBLIC_NOTE.'.md')->assertOk()->assertHeader('Content-Type', 'text/markdown; charset=utf-8')->getContent())
        ->toBe(PUBLIC_DOCUMENT);
});

test('the page has the note in it and points to the Markdown', function () {
    $markdownUrl = url(PUBLIC_NOTE.'.md');
    $response = askFor('text/html')
        ->assertOk()
        ->assertHeader('X-Robots-Tag', 'noindex')
        ->assertHeader('Referrer-Policy', 'same-origin')
        ->assertHeader('Link', "<{$markdownUrl}>; rel=\"alternate\"; type=\"text/markdown\"")
        ->assertSee('<link rel="alternate" type="text/markdown" href="'.$markdownUrl.'">', false)
        ->assertSee('<noscript><pre># Northwind website launch', false)
        ->assertInertia(fn (AssertableInertia $page) => $page
            ->component('PublicNote')
            ->where('note.title', 'Northwind website launch')
            ->missing('note.user_id')
            ->where('auth.user', null));

    expect($response->baseResponse->getVary())->toContain('Accept');
});

test('the Accept header decides the type', function (?string $accept, string $type) {
    expect(askFor($accept)->assertOk()->headers->get('Content-Type'))->toStartWith($type);
})->with([
    'missing' => [null, 'text/html'],
    'anything' => ['*/*', 'text/html'],
    'any text' => ['text/*', 'text/html'],
    'a browser' => ['text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8', 'text/html'],
    'an agent' => ['text/markdown, text/html, */*', 'text/markdown'],
    'Markdown, then anything' => ['text/markdown, */*', 'text/markdown'],
    'anything, then Markdown' => ['*/*, text/markdown', 'text/markdown'],
    'HTML named first' => ['text/html, text/markdown', 'text/html'],
    'Markdown preferred' => ['text/html;q=0.8, text/markdown', 'text/markdown'],
    'HTML preferred' => ['text/markdown;q=0.5, text/html', 'text/html'],
    'Markdown refused' => ['text/markdown;q=0, */*', 'text/html'],
    'HTML refused' => ['text/html;q=0, */*', 'text/markdown'],
    'any case' => ['Text/Markdown', 'text/markdown'],
]);

test('a type a note does not come in is a 406', function (string $accept) {
    $response = askFor($accept)->assertStatus(406);

    expect($response->baseResponse->getVary())->toContain('Accept');
})->with(['application/json', 'image/png', 'text/markdown;q=0']);

test('a link that is gone is a 404 in both types', function () {
    $gone = '/s/Z29uZS1ub3RlLTAwMDAwMQ';

    askFor('text/html', $gone)->assertNotFound()
        ->assertInertia(fn (AssertableInertia $page) => $page->component('PublicNote')->where('note', null));
    askFor('text/markdown', $gone)->assertNotFound()->assertHeader('Content-Type', 'text/markdown; charset=utf-8');
    askFor('*/*', $gone.'.md')->assertNotFound();
});
