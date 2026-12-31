<?php

declare(strict_types=1);

use App\Support\Seal;

function vectors(): array
{
    return json_decode((string) file_get_contents(base_path('../seal/tests/vectors.json')), true);
}

function unb64(string $text): string
{
    return sodium_base642bin($text, SODIUM_BASE64_VARIANT_URLSAFE_NO_PADDING);
}

test('PHP opens every part the Mac and the browser can seal', function () {
    $vectors = vectors();
    expect($vectors['items'])->not->toBeEmpty();

    foreach ($vectors['items'] as $item) {
        $opened = Seal::openItem(unb64($vectors['master_key']), $item['account'], $item['meeting'], $item['part'], unb64($item['sealed']));
        expect($opened)->toBe($item['plaintext']);
    }
});

test('a part moved to another meeting does not open', function () {
    $vectors = vectors();
    $item = $vectors['items'][0];

    Seal::openItem(unb64($vectors['master_key']), $item['account'], 'another-meeting', $item['part'], unb64($item['sealed']));
})->throws(RuntimeException::class);

test('PHP opens a key sealed to the server, and derives the same public key', function () {
    $server = vectors()['server'];

    expect(Seal::openForServer(unb64($server['sealed']), unb64($server['secret_key'])))->toBe(unb64($server['plaintext']))
        ->and(Seal::publicKey(unb64($server['secret_key'])))->toBe(unb64($server['public_key']));
});

test('a key sealed for another server does not open', function () {
    Seal::openForServer(unb64(vectors()['server']['sealed']), str_repeat("\x05", 32));
})->throws(RuntimeException::class);
