<?php

declare(strict_types=1);

namespace App\Ai;

use App\Support\Seal;

/**
 * This server's key pair for AI apps. The secret half comes from the environment, never
 * the database, so a copy of the database alone opens nothing. With no key set, AI apps are off.
 */
class ServerKey
{
    public static function secret(): ?string
    {
        $encoded = config('sift.ai_secret_key');
        if (! is_string($encoded) || $encoded === '') {
            return null;
        }
        $key = base64_decode($encoded, true);

        return $key !== false && strlen($key) === SODIUM_CRYPTO_BOX_SECRETKEYBYTES ? $key : null;
    }

    public static function enabled(): bool
    {
        return self::secret() !== null;
    }

    /** The public half, base64, for a browser to seal a key to. */
    public static function publicKey(): ?string
    {
        $secret = self::secret();

        return $secret === null ? null : base64_encode(Seal::publicKey($secret));
    }
}
