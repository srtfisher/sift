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
                'owner_sealed' => $share->owner_sealed,
                'created_at' => $share->created_at?->toIso8601String(),
            ]);

        return response()->json(['shares' => $shares]);
    }

    public function update(Request $request, string $share): Response
    {
        $user = $this->user($request);
        $data = $request->validate([
            'meeting' => ['required', 'uuid'],
            'sealed' => ['required', 'string'],
            'owner_sealed' => ['required', 'string', 'max:2048'],
        ]);

        $bytes = base64_decode($data['sealed'], true);
        abort_if($bytes === false || $bytes === '', 422, 'The sealed data must be base64.');
        abort_if(strlen($bytes) > Part::MAX_BYTES, 413, 'A shared copy can be at most 2 MB.');

        $existing = Share::find($share);
        abort_if($existing !== null && $existing->user_id !== $user->id, 403);

        $full = $existing === null && $user->shares()->count() >= (int) config('sift.account_shares');
        $used = $user->bytesUsed() - ($existing->size ?? 0);
        abort_if($full || $used + strlen($bytes) > (int) config('sift.account_bytes'), 507, 'This account is full.');

        $meeting = $user->meetings()->where('sync_id', $data['meeting'])->whereNull('deleted_at')->first();
        abort_if($meeting === null, 422, 'That meeting isn’t on the web.');

        $user->shares()->updateOrCreate(
            ['id' => $share],
            ['meeting_id' => $meeting->id, 'sealed' => $data['sealed'], 'owner_sealed' => $data['owner_sealed'], 'size' => strlen($bytes)],
        );

        return response()->noContent();
    }

    public function destroy(Request $request, string $share): Response
    {
        abort_if($this->user($request)->shares()->whereKey($share)->delete() === 0, 404);

        return response()->noContent();
    }

    /**
     * Anyone with the link may fetch the sealed copy. Only the link's key can open it.
     */
    public function show(string $share): JsonResponse
    {
        $found = Share::find($share);
        abort_if($found === null, 404);

        return response()->json(['sealed' => $found->sealed]);
    }

    private function user(Request $request): User
    {
        /** @var User $user */
        $user = $request->user();

        return $user;
    }
}
