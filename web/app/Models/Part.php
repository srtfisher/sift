<?php

declare(strict_types=1);

namespace App\Models;

use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Model;

/**
 * One sealed part of a meeting, stored as base64.
 *
 * @property string $name
 * @property int $version
 * @property int $generation
 * @property string $sealed
 * @property int $size
 */
#[Fillable(['name', 'version', 'generation', 'sealed', 'size'])]
class Part extends Model
{
    public const NAMES = ['meta', 'notes', 'transcript', 'my-notes'];

    public const MAX_BYTES = 2 * 1024 * 1024;

    /**
     * @return array<string, string>
     */
    protected function casts(): array
    {
        return ['version' => 'integer', 'generation' => 'integer', 'size' => 'integer'];
    }
}
