<?php

declare(strict_types=1);

namespace App\Models;

use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Support\Carbon;

/**
 * One synced meeting. The server knows its ID and nothing about its contents.
 * A deleted meeting stays as a tombstone so a stale device cannot bring it back.
 *
 * @property int $id
 * @property string $sync_id
 * @property int $version
 * @property Carbon|null $deleted_at
 */
#[Fillable(['sync_id', 'version', 'deleted_at'])]
class Meeting extends Model
{
    /**
     * @return HasMany<Part, $this>
     */
    public function parts(): HasMany
    {
        return $this->hasMany(Part::class);
    }

    /**
     * @return HasMany<Share, $this>
     */
    public function shares(): HasMany
    {
        return $this->hasMany(Share::class);
    }

    /**
     * @return array<string, string>
     */
    protected function casts(): array
    {
        return ['deleted_at' => 'datetime', 'version' => 'integer'];
    }
}
