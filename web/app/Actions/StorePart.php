<?php

declare(strict_types=1);

namespace App\Actions;

use App\Models\Part;
use App\Models\User;
use Illuminate\Http\Exceptions\HttpResponseException;
use Illuminate\Support\Facades\DB;

class StorePart
{
    /**
     * Stores a sealed part if the device has seen the latest version of it.
     *
     * $match is the part version the device last saw, or null for "this part is new".
     * $revive is the tombstone version the device knows, when it means to undo a delete.
     *
     * @return array{version: int, meeting_version: int}
     */
    public function handle(User $user, string $syncId, string $name, string $sealed, int $size, int $generation, ?int $match, ?int $revive): array
    {
        return DB::transaction(function () use ($user, $syncId, $name, $sealed, $size, $generation, $match, $revive): array {
            $wrap = $user->passphraseWrap();
            if ($wrap === null || $generation < $wrap->generation) {
                $this->refuse(409, ['message' => 'This device’s key is out of date.', 'generation' => $wrap?->generation]);
            }

            $meeting = $user->meetings()->where('sync_id', $syncId)->lockForUpdate()->first();
            if ($meeting?->deleted_at !== null && $revive !== $meeting->version) {
                $this->refuse(410, ['message' => 'This meeting was deleted.', 'meeting_version' => $meeting->version]);
            }

            $part = $meeting?->parts()->where('name', $name)->first();
            $current = $part instanceof Part ? $part->version : 0;
            if ($match !== ($current === 0 ? null : $current)) {
                $this->refuse(412, ['message' => 'This part has changed.', 'version' => $current]);
            }

            $used = $user->bytesUsed() - ($part instanceof Part ? $part->size : 0);
            if ($used + $size > (int) config('sift.account_bytes')) {
                $this->refuse(507, ['message' => 'This account is full.']);
            }

            $meeting ??= $user->meetings()->create(['sync_id' => $syncId, 'version' => 1]);
            if ($meeting->deleted_at !== null) {
                $meeting->update(['deleted_at' => null, 'version' => $meeting->version + 1]);
            }

            $part = $meeting->parts()->updateOrCreate(
                ['name' => $name],
                ['sealed' => $sealed, 'size' => $size, 'generation' => $generation, 'version' => $current + 1],
            );

            return ['version' => $part->version, 'meeting_version' => $meeting->version];
        });
    }

    /**
     * @param  array<string, mixed>  $body
     */
    private function refuse(int $status, array $body): never
    {
        throw new HttpResponseException(response()->json($body, $status));
    }
}
