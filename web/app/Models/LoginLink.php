<?php

declare(strict_types=1);

namespace App\Models;

use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Carbon;

/**
 * A one-time sign-in link. Only a hash of its token is stored.
 *
 * @property string $email
 * @property string $token_hash
 * @property string|null $intended
 * @property Carbon $expires_at
 * @property Carbon|null $used_at
 */
#[Fillable(['email', 'token_hash', 'intended', 'expires_at', 'used_at'])]
class LoginLink extends Model
{
    public static function findUsable(string $token): ?self
    {
        return self::query()
            ->where('token_hash', hash('sha256', $token))
            ->whereNull('used_at')
            ->where('expires_at', '>', now())
            ->first();
    }

    /**
     * @return array<string, string>
     */
    protected function casts(): array
    {
        return ['expires_at' => 'datetime', 'used_at' => 'datetime'];
    }
}
