<?php

declare(strict_types=1);

use App\Models\DeviceRequest;
use App\Models\User;
use Inertia\Testing\AssertableInertia;
use Laravel\Sanctum\Sanctum;

function challengeFor(string $verifier): string
{
    return rtrim(strtr(base64_encode(hash('sha256', $verifier, true)), '+/', '-_'), '=');
}

const VERIFIER = 'a-verifier-that-is-long-enough-to-be-a-real-one-0123456789';

/** Approves a device as the given user and returns the one-time code from the sift:// link. */
function approveDevice(User $user, string $verifier = VERIFIER): string
{
    test()->actingAs($user)
        ->post('/devices/connect', ['name' => 'Priya’s MacBook', 'challenge' => challengeFor($verifier)])
        ->assertRedirect('/devices/approved');
    $url = (string) session('device_url');
    expect($url)->toStartWith('sift://sync/connected?code=');

    return substr($url, strlen('sift://sync/connected?code='));
}

test('the approval page needs sign-in and comes back after it', function () {
    $this->get('/devices/connect?name=Mac&challenge='.challengeFor(VERIFIER))->assertRedirect('/login');

    expect(session('url.intended'))->toContain('/devices/connect?')->toContain('name=Mac');
});

test('the approval page names the device', function () {
    $this->actingAs(User::factory()->create())
        ->get('/devices/connect?name=Priya%E2%80%99s%20MacBook&challenge='.challengeFor(VERIFIER))
        ->assertInertia(fn (AssertableInertia $page) => $page
            ->component('ApproveDevice')
            ->where('name', 'Priya’s MacBook')
            ->where('challenge', challengeFor(VERIFIER)));
});

test('a request without a proper challenge is rejected', function () {
    $this->actingAs(User::factory()->create())->get('/devices/connect?name=Mac&challenge=short')->assertStatus(400);
});

test('the device code flow issues a token only for the right verifier', function () {
    $user = User::factory()->create();
    $code = approveDevice($user);
    auth()->forgetGuards();

    $this->postJson('/api/v1/devices/token', ['code' => $code, 'verifier' => 'the-wrong-verifier-the-wrong-verifier-0123456789'])
        ->assertUnprocessable();

    $response = $this->postJson('/api/v1/devices/token', ['code' => $code, 'verifier' => VERIFIER])
        ->assertOk()
        ->assertJsonPath('account.email', $user->email)
        ->assertJsonPath('account.id', $user->id);

    $this->withToken($response->json('token'))->getJson('/api/v1/account')->assertOk()->assertJson(['email' => $user->email]);
    expect($user->tokens()->sole()->name)->toBe('Priya’s MacBook');
});

test('a device code works once', function () {
    $code = approveDevice(User::factory()->create());
    auth()->forgetGuards();

    $this->postJson('/api/v1/devices/token', ['code' => $code, 'verifier' => VERIFIER])->assertOk();
    $this->postJson('/api/v1/devices/token', ['code' => $code, 'verifier' => VERIFIER])->assertUnprocessable();
});

test('a device code expires after five minutes', function () {
    $code = approveDevice(User::factory()->create());
    auth()->forgetGuards();

    $this->travel(6)->minutes();

    $this->postJson('/api/v1/devices/token', ['code' => $code, 'verifier' => VERIFIER])->assertUnprocessable();
});

test('only a hash of the device code is stored', function () {
    $code = approveDevice(User::factory()->create());

    expect(DeviceRequest::sole()->code_hash)->toBe(hash('sha256', $code));
});

test('the approved page shows the link back to Sift once', function () {
    $user = User::factory()->create();
    approveDevice($user);

    $this->get('/devices/approved')->assertInertia(fn (AssertableInertia $page) => $page
        ->component('DeviceApproved')
        ->where('url', fn (string $url) => str_starts_with($url, 'sift://sync/connected?code=')));
    $this->get('/devices/approved')->assertRedirect('/notes');
});

test('devices are listed and can be signed out one at a time', function () {
    $user = User::factory()->create();
    $mac = $user->createToken('MacBook');
    $studio = $user->createToken('Mac Studio');
    User::factory()->create()->createToken('Someone else’s Mac');

    $list = $this->withToken($mac->plainTextToken)->getJson('/api/v1/devices')->assertOk()->json('devices');
    expect(array_column($list, 'name'))->toBe(['MacBook', 'Mac Studio'])
        ->and(array_column($list, 'current'))->toBe([true, false]);

    $this->deleteJson('/api/v1/devices/'.$studio->accessToken->id)->assertNoContent();
    expect($user->tokens()->pluck('name')->all())->toBe(['MacBook']);
});

test('a device cannot sign out another account\'s device', function () {
    $other = User::factory()->create()->createToken('Not yours');
    Sanctum::actingAs(User::factory()->create());

    $this->deleteJson('/api/v1/devices/'.$other->accessToken->id)->assertNotFound();
    $this->assertDatabaseCount('personal_access_tokens', 1);
});
