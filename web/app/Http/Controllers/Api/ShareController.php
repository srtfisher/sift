<?php

declare(strict_types=1);

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Part;
use App\Models\Share;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;

class ShareController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        $shares = $this->user($request)->shares()->with('meeting')->orderBy('created_at')->get()
            ->map(fn (Share $share) => [
                'id' => $share->id,
                'meeting' => $share->meeting->sync_id,
                'action_items' => $share->action_items,
                'created_at' => $share->created_at?->toIso8601String(),
            ]);

        return response()->json(['shares' => $shares]);
    }

    public function update(Request $request, string $share): Response
    {
        $user = $this->user($request);
        $data = $request->validate([
            'meeting' => ['required', 'uuid'],
            'title' => ['present', 'nullable', 'string', 'max:1000'],
            'started_at' => ['present', 'nullable', 'integer', 'min:0'],
            'duration_minutes' => ['present', 'nullable', 'integer', 'min:0', 'max:100000'],
            'markdown' => ['present', 'nullable', 'string'],
            'action_items' => ['required', 'boolean'],
        ]);

        $markdown = $data['markdown'] ?? '';
        $size = strlen($markdown);
        abort_if($size > Part::MAX_BYTES, 413, 'A shared copy can be at most 2 MB.');

        $existing = Share::find($share);
        abort_if($existing !== null && $existing->user_id !== $user->id, 403);

        $full = $existing === null && $user->shares()->count() >= (int) config('sift.account_shares');
        $used = $user->bytesUsed() - ($existing->size ?? 0);
        abort_if($full || $used + $size > (int) config('sift.account_bytes'), 507, 'This account is full.');

        $meeting = $user->meetings()->where('sync_id', $data['meeting'])->whereNull('deleted_at')->first();
        abort_if($meeting === null, 422, 'That meeting isn’t on the web.');

        $user->shares()->updateOrCreate(
            ['id' => $share],
            [
                'meeting_id' => $meeting->id,
                'title' => $data['title'] ?? 'Untitled meeting',
                'started_at' => $data['started_at'],
                'duration_minutes' => $data['duration_minutes'],
                'markdown' => $markdown,
                'action_items' => $data['action_items'],
                'size' => $size,
            ],
        );

        return response()->noContent();
    }

    public function destroy(Request $request, string $share): Response
    {
        abort_if($this->user($request)->shares()->whereKey($share)->delete() === 0, 404);

        return response()->noContent();
    }

    private function user(Request $request): User
    {
        /** @var User $user */
        $user = $request->user();

        return $user;
    }
}
