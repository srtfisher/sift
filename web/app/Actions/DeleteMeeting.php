<?php

declare(strict_types=1);

namespace App\Actions;

use App\Models\User;
use Illuminate\Support\Facades\DB;

class DeleteMeeting
{
    /**
     * Deletes a meeting's sealed parts and public links, and leaves a tombstone. Returns the tombstone's version.
     */
    public function handle(User $user, string $syncId): int
    {
        return DB::transaction(function () use ($user, $syncId): int {
            $meeting = $user->meetings()->where('sync_id', $syncId)->lockForUpdate()->first();
            if ($meeting === null) {
                return $user->meetings()->create(['sync_id' => $syncId, 'version' => 1, 'deleted_at' => now()])->version;
            }
            if ($meeting->deleted_at !== null) {
                return $meeting->version;
            }

            $meeting->parts()->delete();
            $meeting->shares()->delete();
            $meeting->update(['deleted_at' => now(), 'version' => $meeting->version + 1]);

            return $meeting->version;
        });
    }
}
