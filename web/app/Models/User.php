<?php

declare(strict_types=1);

namespace App\Models;

use Database\Factories\UserFactory;
use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Concerns\HasUuids;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Foundation\Auth\User as Authenticatable;
use Illuminate\Support\Carbon;
use Laravel\Passkeys\Contracts\PasskeyUser;
use Laravel\Passkeys\PasskeyAuthenticatable;
use Laravel\Sanctum\HasApiTokens;

/**
 * @property string $id
 * @property string $email
 * @property Carbon|null $onboarded_at
 */
#[Fillable(['email'])]
class User extends Authenticatable implements PasskeyUser
{
    use HasApiTokens;

    /** @use HasFactory<UserFactory> */
    use HasFactory;

    use HasUuids;
    use PasskeyAuthenticatable;

    /**
     * @return array<string, string>
     */
    protected function casts(): array
    {
        return ['onboarded_at' => 'datetime'];
    }

    /**
     * @return HasMany<KeyWrap, $this>
     */
    public function keyWraps(): HasMany
    {
        return $this->hasMany(KeyWrap::class);
    }

    /**
     * @return HasMany<Meeting, $this>
     */
    public function meetings(): HasMany
    {
        return $this->hasMany(Meeting::class);
    }

    /**
     * @return HasMany<DeviceRequest, $this>
     */
    public function deviceRequests(): HasMany
    {
        return $this->hasMany(DeviceRequest::class);
    }

    /**
     * @return HasMany<Share, $this>
     */
    public function shares(): HasMany
    {
        return $this->hasMany(Share::class);
    }

    public function passphraseWrap(): ?KeyWrap
    {
        return $this->keyWraps()->where('kind', KeyWrap::PASSPHRASE)->first();
    }

    /** Bytes of sealed data stored for this account, public links included. */
    public function bytesUsed(): int
    {
        return (int) Part::whereIn('meeting_id', $this->meetings()->select('id'))->sum('size')
            + (int) $this->shares()->sum('size');
    }
}
