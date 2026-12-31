<?php

declare(strict_types=1);

namespace App\Support;

use RuntimeException;

/**
 * Opens what the `seal` crate seals. The server only gets to use this for an account
 * that has connected an AI app and handed over a copy of its key for that purpose.
 */
class Seal
{
    private const VERSION = "\x01";

    private const NONCE_BYTES = 24;

    /**
     * Opens one sealed part of a meeting. Fails if the part was moved to another account, meeting or part.
     */
    public static function openItem(string $masterKey, string $account, string $meeting, string $part, string $sealed): string
    {
        $key = hash_hkdf('sha256', $masterKey, 32, 'sift/v1/item');
        $context = 'sift/v1/item';
        foreach ([$account, $meeting, $part] as $field) {
            $context .= pack('N', strlen($field)).$field;
        }

        if (strlen($sealed) < 1 + self::NONCE_BYTES + SODIUM_CRYPTO_AEAD_XCHACHA20POLY1305_IETF_ABYTES || $sealed[0] !== self::VERSION) {
            throw new RuntimeException('This part is in a format the server does not know.');
        }

        $opened = sodium_crypto_aead_xchacha20poly1305_ietf_decrypt(
            substr($sealed, 1 + self::NONCE_BYTES),
            $context,
            substr($sealed, 1, self::NONCE_BYTES),
            $key,
        );
        if ($opened === false) {
            throw new RuntimeException('This part could not be opened.');
        }

        return $opened;
    }

    /**
     * Opens a key that a browser sealed to this server's public key.
     */
    public static function openForServer(string $sealed, string $secretKey): string
    {
        $opened = sodium_crypto_box_seal_open(
            $sealed,
            sodium_crypto_box_keypair_from_secretkey_and_publickey($secretKey, sodium_crypto_box_publickey_from_secretkey($secretKey)),
        );
        if ($opened === false) {
            throw new RuntimeException('This key was not sealed for this server.');
        }

        return $opened;
    }

    public static function publicKey(string $secretKey): string
    {
        return sodium_crypto_box_publickey_from_secretkey($secretKey);
    }
}
