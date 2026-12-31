<?php

declare(strict_types=1);

use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

pest()->extend(TestCase::class)->use(RefreshDatabase::class)
    ->beforeEach(fn () => config(['sift.marketing' => true, 'sift.signups' => 'open', 'sift.signup_token' => null]))
    ->in('Feature');

/** Base64 of random bytes, standing in for data sealed on a device. */
function sealed(int $bytes = 48): string
{
    return base64_encode(random_bytes($bytes));
}

/**
 * @return array<string, mixed>
 */
function keyWrap(int $generation = 1): array
{
    return [
        'v' => 1,
        'generation' => $generation,
        'kdf' => ['mem_kib' => 65536, 'passes' => 3, 'lanes' => 1],
        'salt' => 'c2FsdHNhbHRzYWx0c2FsdA',
        'sealed' => 'c2VhbGVkLW1hc3Rlci1rZXk',
    ];
}

/** A signed-in account that already has a key, as after turning sync on. */
function syncingUser(): User
{
    $user = User::factory()->create();
    $user->keyWraps()->create(['kind' => 'passphrase', 'generation' => 1, 'wrap' => keyWrap()]);
    Sanctum::actingAs($user);

    return $user;
}
