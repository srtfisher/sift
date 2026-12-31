<?php

declare(strict_types=1);

namespace App\Models;

use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Support\Carbon;

/**
 * One AI app an account has connected. It holds a copy of the account's key sealed to
 * this server, which is what lets the server read notes for that app and no other.
 *
 * @property string $user_id
 * @property string $client_id
 * @property string $client_name
 * @property string $sealed_key
 * @property Carbon|null $last_used_at
 */
#[Fillable(['user_id', 'client_id', 'client_name', 'sealed_key', 'last_used_at'])]
class AiGrant extends Model
{
    /**
     * @return array<string, string>
     */
    protected function casts(): array
    {
        return ['last_used_at' => 'datetime'];
    }
}
