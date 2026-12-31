<?php

declare(strict_types=1);

namespace App\Models;

use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Support\Carbon;
use Illuminate\Support\Str;

/**
 * A public link's copy of a meeting. Unlike synced notes it is not sealed: anyone with the link can read it.
 *
 * @property string $id
 * @property string $user_id
 * @property string $title
 * @property int|null $started_at Milliseconds since 1970
 * @property int|null $duration_minutes
 * @property string $markdown
 * @property bool $action_items
 * @property int $size
 * @property-read Meeting $meeting
 */
#[Fillable(['id', 'meeting_id', 'title', 'started_at', 'duration_minutes', 'markdown', 'action_items', 'size'])]
class Share extends Model
{
    public $incrementing = false;

    protected $keyType = 'string';

    /**
     * @return array<string, string>
     */
    protected function casts(): array
    {
        return ['started_at' => 'integer', 'duration_minutes' => 'integer', 'action_items' => 'boolean', 'size' => 'integer'];
    }

    /**
     * @return BelongsTo<Meeting, $this>
     */
    public function meeting(): BelongsTo
    {
        return $this->belongsTo(Meeting::class);
    }

    /** The whole note as one Markdown document. */
    public function document(): string
    {
        $details = implode(' · ', array_filter([
            $this->started_at === null ? null : Carbon::createFromTimestampMsUTC($this->started_at)->format('l, F j, Y \a\t H:i \U\T\C'),
            $this->duration_minutes === null ? null : "{$this->duration_minutes} min",
        ]));

        return implode("\n\n", array_filter(['# '.Str::squish($this->title), $details, trim($this->markdown)], fn (string $part) => $part !== ''))."\n";
    }
}
