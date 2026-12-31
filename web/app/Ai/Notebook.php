<?php

declare(strict_types=1);

namespace App\Ai;

use App\Models\Part;
use App\Models\User;
use App\Support\Seal;
use Throwable;

/**
 * An account's meetings, opened with a key the account granted to one AI app.
 * Nothing it opens is stored or logged.
 */
class Notebook
{
    public function __construct(private User $user, private string $masterKey) {}

    /**
     * Every meeting's details, newest first. A meeting that can't be opened is left out.
     *
     * @return list<array{id: string, title: string, started_at: int|null, duration_minutes: int|null, app: string|null, attendees: list<string>, tags: list<string>, has_open_items: bool, snippet: string|null}>
     */
    public function meetings(): array
    {
        $parts = Part::query()
            ->join('meetings', 'meetings.id', '=', 'parts.meeting_id')
            ->where('meetings.user_id', $this->user->id)
            ->whereNull('meetings.deleted_at')
            ->where('parts.name', 'meta')
            ->get(['meetings.sync_id as meeting', 'parts.sealed']);

        $meetings = [];
        foreach ($parts as $part) {
            $id = (string) $part->getAttribute('meeting');
            try {
                $meta = json_decode($this->open($id, 'meta', $part->sealed), true, flags: JSON_THROW_ON_ERROR);
            } catch (Throwable) {
                continue;
            }
            if (! is_array($meta)) {
                continue;
            }
            $meetings[] = [
                'id' => $id,
                'title' => is_string($meta['title'] ?? null) ? $meta['title'] : 'Untitled meeting',
                'started_at' => is_int($meta['started_at'] ?? null) ? $meta['started_at'] : null,
                'duration_minutes' => is_int($meta['duration_minutes'] ?? null) ? $meta['duration_minutes'] : null,
                'app' => is_string($meta['app'] ?? null) ? $meta['app'] : null,
                'attendees' => array_values(array_filter(array_map(
                    static fn (mixed $person): ?string => is_array($person) && is_string($person['name'] ?? null) ? $person['name'] : null,
                    is_array($meta['attendees'] ?? null) ? $meta['attendees'] : [],
                ))),
                'tags' => array_values(array_filter(is_array($meta['tags'] ?? null) ? $meta['tags'] : [], 'is_string')),
                'has_open_items' => ($meta['has_open_items'] ?? false) === true,
                'snippet' => is_string($meta['snippet'] ?? null) ? $meta['snippet'] : null,
            ];
        }
        usort($meetings, static fn (array $a, array $b): int => ($b['started_at'] ?? 0) <=> ($a['started_at'] ?? 0));

        return $meetings;
    }

    /** One part of a meeting as text, or null when the meeting has no such part. */
    public function part(string $meeting, string $name): ?string
    {
        $part = Part::query()
            ->join('meetings', 'meetings.id', '=', 'parts.meeting_id')
            ->where('meetings.user_id', $this->user->id)
            ->whereNull('meetings.deleted_at')
            ->where('meetings.sync_id', $meeting)
            ->where('parts.name', $name)
            ->first(['parts.sealed']);

        return $part === null ? null : $this->open($meeting, $name, $part->sealed);
    }

    private function open(string $meeting, string $part, string $sealed): string
    {
        return Seal::openItem($this->masterKey, $this->user->id, $meeting, $part, (string) base64_decode($sealed, true));
    }
}
