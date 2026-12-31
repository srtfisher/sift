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

/**
 * What the browser uploads to make a public link.
 *
 * @return array<string, mixed>
 */
function sharedCopy(string $meeting, string $markdown = "The launch moves to Friday.\n\n## Decisions\n\n- Launch on Friday"): array
{
    return [
        'meeting' => $meeting,
        'title' => 'Northwind website launch',
        'started_at' => 1798000000000,
        'duration_minutes' => 32,
        'markdown' => $markdown,
        'action_items' => false,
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

/** Seals text the way the Mac does, so tests can stand in for a synced meeting. */
function sealForTest(string $masterKey, string $account, string $meeting, string $part, string $text): string
{
    $context = 'sift/v1/item';
    foreach ([$account, $meeting, $part] as $field) {
        $context .= pack('N', strlen($field)).$field;
    }
    $nonce = random_bytes(24);
    $key = hash_hkdf('sha256', $masterKey, 32, 'sift/v1/item');

    return base64_encode("\x01".$nonce.sodium_crypto_aead_xchacha20poly1305_ietf_encrypt($text, $context, $nonce, $key));
}
