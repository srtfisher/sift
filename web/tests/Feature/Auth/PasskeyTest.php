<?php

declare(strict_types=1);

use App\Models\User;
use Laravel\Passkeys\Passkey;

function passkeyFor(User $user, string $name = 'MacBook'): Passkey
{
    return $user->passkeys()->forceCreate([
        'user_id' => $user->id,
        'name' => $name,
        'credential_id' => 'credential-'.fake()->uuid(),
        'credential' => ['publicKey' => 'not-a-real-key'],
    ]);
}

test('anyone can ask to sign in with a passkey', function () {
    $this->getJson('/passkeys/login/options')->assertOk()->assertJsonStructure(['options' => ['challenge']]);
});

test('adding a passkey needs sign-in, and no password', function () {
    $this->getJson('/user/passkeys/options')->assertUnauthorized();

    $user = User::factory()->create(['email' => 'priya@example.com']);
    $this->actingAs($user)->getJson('/user/passkeys/options')
        ->assertOk()
        ->assertJsonPath('options.user.name', 'priya@example.com')
        ->assertJsonStructure(['options' => ['challenge', 'rp' => ['id']]]);
});

test('an account lists its own passkeys', function () {
    $user = User::factory()->create();
    $mine = passkeyFor($user, 'MacBook');
    passkeyFor(User::factory()->create(), 'Someone else’s');

    $this->actingAs($user)->getJson('/api/v1/passkeys')->assertOk()->assertExactJson([
        'passkeys' => [['id' => $mine->id, 'name' => 'MacBook', 'last_used_at' => null]],
    ]);
});

test('an account can remove its own passkey and nobody else\'s', function () {
    $user = User::factory()->create();
    $mine = passkeyFor($user);
    $theirs = passkeyFor(User::factory()->create());

    $this->actingAs($user)->deleteJson("/user/passkeys/{$mine->id}")->assertSuccessful();
    $this->deleteJson("/user/passkeys/{$theirs->id}")->assertForbidden();

    expect(Passkey::pluck('id')->all())->toBe([$theirs->id]);
});

test('deleting the account removes its passkeys', function () {
    $user = User::factory()->create();
    passkeyFor($user);

    $this->actingAs($user)->deleteJson('/api/v1/account')->assertNoContent();

    $this->assertDatabaseCount('passkeys', 0);
});

test('a passkey sign-in lands on the notes', function () {
    expect(config('passkeys.redirect'))->toBe('/notes')
        ->and(config('passkeys.management_middleware'))->toBe([]);
});
