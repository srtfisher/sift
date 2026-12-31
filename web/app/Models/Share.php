<?php

declare(strict_types=1);

namespace App\Models;

use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

/**
 * A public link's copy of a meeting, sealed with a key that only exists in the link.
 * `owner_sealed` holds that key sealed for the owner, so their library can show the link again.
 *
 * @property string $id
 * @property string $user_id
 * @property string $sealed
 * @property string $owner_sealed
 * @property int $size
 * @property-read Meeting $meeting
 */
#[Fillable(['id', 'meeting_id', 'sealed', 'owner_sealed', 'size'])]
class Share extends Model
{
    public $incrementing = false;

    protected $keyType = 'string';

    /**
     * @return BelongsTo<Meeting, $this>
     */
    public function meeting(): BelongsTo
    {
        return $this->belongsTo(Meeting::class);
    }
}
