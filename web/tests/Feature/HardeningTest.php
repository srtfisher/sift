<?php

declare(strict_types=1);

use App\Models\Meeting;
use App\Models\Share;
use Illuminate\Http\Middleware\TrustProxies;

afterEach(fn () => TrustProxies::flushState());

test('a secure request is told to stay on HTTPS, and a plain one is not', function () {
    expect($this->get('http://localhost/login')->headers->has('Strict-Transport-Security'))->toBeFalse();

    $this->get('https://localhost/login')
        ->assertHeader('Strict-Transport-Security', 'max-age=31536000; includeSubDomains');
});

test('behind a trusted proxy the visitor is seen, not the proxy', function () {
    TrustProxies::at('*');

    $this->withHeaders(['X-Forwarded-For' => '203.0.113.9', 'X-Forwarded-Proto' => 'https'])
        ->get('/login')
        ->assertHeader('Strict-Transport-Security');
    expect(request()->ip())->toBe('203.0.113.9');
});

test('an untrusted forwarded address is ignored', function () {
    $this->withHeaders(['X-Forwarded-For' => '203.0.113.9', 'X-Forwarded-Proto' => 'https'])->get('/login');

    expect(request()->ip())->not->toBe('203.0.113.9');
});

test('shared copies count toward the account limit', function () {
    syncingUser();
    config(['sift.account_bytes' => 300]);
    $meeting = '5f0c1c5e-2f0b-4d5e-9b1a-000000000002';
    $this->withHeaders(['If-Match' => '*'])->putJson("/api/v1/items/{$meeting}/meta", ['sealed' => sealed(100), 'generation' => 1]);
    $share = fn (string $id, int $bytes) => $this->putJson("/api/v1/shares/{$id}", [
        'meeting' => $meeting, 'sealed' => sealed($bytes), 'owner_sealed' => sealed(),
    ]);

    $share('c2hhcmUtaWQtMDAwMDAwMQ', 150)->assertNoContent();
    $share('c2hhcmUtaWQtMDAwMDAwMg', 51)->assertStatus(507);
    $share('c2hhcmUtaWQtMDAwMDAwMQ', 200)->assertNoContent();

    $this->getJson('/api/v1/account')->assertJson(['bytes_used' => 300]);
    expect(Share::count())->toBe(1);
});

test('an account can have only so many public links', function () {
    syncingUser();
    config(['sift.account_shares' => 2]);
    $meeting = '5f0c1c5e-2f0b-4d5e-9b1a-000000000002';
    $this->withHeaders(['If-Match' => '*'])->putJson("/api/v1/items/{$meeting}/meta", ['sealed' => sealed(), 'generation' => 1]);
    $share = fn (string $id) => $this->putJson("/api/v1/shares/{$id}", [
        'meeting' => $meeting, 'sealed' => sealed(), 'owner_sealed' => sealed(),
    ]);

    $share('c2hhcmUtaWQtMDAwMDAwMQ')->assertNoContent();
    $share('c2hhcmUtaWQtMDAwMDAwMg')->assertNoContent();
    $share('c2hhcmUtaWQtMDAwMDAwMw')->assertStatus(507);
    $share('c2hhcmUtaWQtMDAwMDAwMQ')->assertNoContent();
});

test('deleting a meeting the server never had stores nothing', function () {
    syncingUser();

    $this->deleteJson('/api/v1/items/5f0c1c5e-2f0b-4d5e-9b1a-00000000ffff')
        ->assertOk()->assertExactJson(['meeting_version' => 0]);

    expect(Meeting::count())->toBe(0);
});
