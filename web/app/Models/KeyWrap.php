<?php

declare(strict_types=1);

namespace App\Models;

use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Model;

/**
 * An account's master key, sealed on a device. The server stores it and cannot open it.
 *
 * @property string $kind
 * @property int $generation
 * @property array<string, mixed> $wrap
 */
#[Fillable(['kind', 'generation', 'wrap'])]
class KeyWrap extends Model
{
    public const PASSPHRASE = 'passphrase';

    /**
     * @return array<string, string>
     */
    protected function casts(): array
    {
        return ['wrap' => 'array', 'generation' => 'integer'];
    }
}
