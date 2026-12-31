<?php

declare(strict_types=1);

namespace App\Http\Controllers\Api;

use App\Actions\DeleteMeeting;
use App\Actions\StorePart;
use App\Http\Controllers\Controller;
use App\Models\Meeting;
use App\Models\Part;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Validation\Rule;

class ItemController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        $meetings = $this->user($request)->meetings()
            ->with(['parts' => fn ($parts) => $parts->select(['id', 'meeting_id', 'name', 'version', 'generation', 'size'])->orderBy('id')])
            ->orderBy('id')
            ->get()
            ->map(fn (Meeting $meeting) => [
                'id' => $meeting->sync_id,
                'version' => $meeting->version,
                'deleted_at' => $meeting->deleted_at?->toIso8601String(),
                'parts' => $meeting->parts->map(fn (Part $part) => [
                    'part' => $part->name,
                    'version' => $part->version,
                    'generation' => $part->generation,
                    'size' => $part->size,
                ])->all(),
            ]);

        return response()->json(['meetings' => $meetings]);
    }

    public function metas(Request $request): JsonResponse
    {
        $metas = Part::query()
            ->join('meetings', 'meetings.id', '=', 'parts.meeting_id')
            ->where('meetings.user_id', $this->user($request)->id)
            ->whereNull('meetings.deleted_at')
            ->where('parts.name', 'meta')
            ->orderBy('meetings.id')
            ->get(['meetings.sync_id as meeting', 'parts.version', 'parts.generation', 'parts.sealed'])
            ->map(fn (Part $part) => [
                'meeting' => $part->getAttribute('meeting'),
                'version' => $part->version,
                'generation' => $part->generation,
                'sealed' => $part->sealed,
            ]);

        return response()->json(['metas' => $metas]);
    }

    public function show(Request $request, string $meeting, string $part): JsonResponse
    {
        $found = $this->user($request)->meetings()->where('sync_id', $meeting)->first();
        abort_if($found === null, 404);
        abort_if($found->deleted_at !== null, 410);

        $stored = $found->parts()->where('name', $part)->first();
        abort_if($stored === null, 404);

        return response()->json(['version' => $stored->version, 'generation' => $stored->generation, 'sealed' => $stored->sealed]);
    }

    public function update(Request $request, string $meeting, string $part, StorePart $store): JsonResponse
    {
        validator(['part' => $part], ['part' => [Rule::in(Part::NAMES)]])->validate();
        $data = $request->validate([
            'sealed' => ['required', 'string'],
            'generation' => ['required', 'integer', 'min:1'],
        ]);

        $bytes = base64_decode($data['sealed'], true);
        abort_if($bytes === false || $bytes === '', 422, 'The sealed data must be base64.');
        abort_if(strlen($bytes) > Part::MAX_BYTES, 413, 'A part can be at most 2 MB.');

        $match = $request->header('If-Match');
        abort_if(! is_string($match) || ($match !== '*' && ! ctype_digit($match)), 428, 'Send If-Match with the version you last saw, or * for a new part.');
        $revive = $request->header('X-Sift-Revive');

        return response()->json($store->handle(
            $this->user($request),
            $meeting,
            $part,
            $data['sealed'],
            strlen($bytes),
            (int) $data['generation'],
            $match === '*' ? null : (int) $match,
            is_string($revive) && ctype_digit($revive) ? (int) $revive : null,
        ));
    }

    public function destroy(Request $request, string $meeting, DeleteMeeting $delete): JsonResponse
    {
        return response()->json(['meeting_version' => $delete->handle($this->user($request), $meeting)]);
    }

    private function user(Request $request): User
    {
        /** @var User $user */
        $user = $request->user();

        return $user;
    }
}
