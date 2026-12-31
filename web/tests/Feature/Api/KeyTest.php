<?php

declare(strict_types=1);

use App\Models\User;
use Laravel\Sanctum\Sanctum;

test('an account starts without a key', function () {
    Sanctum::actingAs(User::factory()->create());

    $this->getJson('/api/v1/key')->assertNotFound();
    $this->getJson('/api/v1/account')->assertOk()->assertJson(['has_key' => false, 'generation' => null]);
});

test('a key wrap is stored and returned unchanged', function () {
    $user = User::factory()->create();
    Sanctum::actingAs($user);

    $this->putJson('/api/v1/key', keyWrap())->assertNoContent();

    $this->getJson('/api/v1/key')->assertOk()->assertExactJson(keyWrap());
    $this->getJson('/api/v1/account')->assertJson([
        'id' => $user->id,
        'email' => $user->email,
        'has_key' => true,
        'generation' => 1,
        'bytes_used' => 0,
        'bytes_limit' => 500 * 1024 * 1024,
    ]);
});

test('a key wrap can be replaced at the same or a newer generation, never an older one', function () {
    syncingUser();

    $this->putJson('/api/v1/key', [...keyWrap(), 'salt' => 'bmV3LXNhbHQtbmV3LXNhbHQ'])->assertNoContent();
    $this->putJson('/api/v1/key', keyWrap(2))->assertNoContent();
    $this->putJson('/api/v1/key', keyWrap(1))->assertConflict();

    $this->getJson('/api/v1/key')->assertJson(['generation' => 2]);
});

test('a malformed key wrap is rejected', function (array $change) {
    Sanctum::actingAs(User::factory()->create());

    $this->putJson('/api/v1/key', array_replace_recursive(keyWrap(), $change))->assertUnprocessable();
})->with([
    'no version' => [['v' => null]],
    'generation zero' => [['generation' => 0]],
    'kdf not numbers' => [['kdf' => ['mem_kib' => 'lots']]],
    'empty seal' => [['sealed' => '']],
]);

test('the key needs sign-in and is per account', function () {
    $this->getJson('/api/v1/key')->assertUnauthorized();

    syncingUser();
    Sanctum::actingAs(User::factory()->create());
    $this->getJson('/api/v1/key')->assertNotFound();
});
