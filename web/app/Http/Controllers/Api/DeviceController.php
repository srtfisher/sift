<?php

declare(strict_types=1);

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\DeviceRequest;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\ValidationException;
use Laravel\Sanctum\PersonalAccessToken;

class DeviceController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        /** @var User $user */
        $user = $request->user();
        // A browser session has no device token, so none is marked as the current one.
        $bearer = $request->bearerToken();
        $currentId = $bearer === null ? null : PersonalAccessToken::findToken($bearer)?->getKey();

        return response()->json(['devices' => $user->tokens()->orderBy('id')->get()->map(fn (PersonalAccessToken $token) => [
            'id' => $token->getKey(),
            'name' => $token->name,
            'last_used_at' => $token->last_used_at?->toIso8601String(),
            'current' => $token->getKey() === $currentId,
        ])]);
    }

    public function destroy(Request $request, int $device): Response
    {
        /** @var User $user */
        $user = $request->user();
        abort_if($user->tokens()->whereKey($device)->delete() === 0, 404);

        return response()->noContent();
    }

    /**
     * Exchanges an approved one-time code for a device token. The verifier proves the
     * caller is the app that started the request, not one that intercepted the sift:// link.
     */
    public function token(Request $request): JsonResponse
    {
        $data = $request->validate([
            'code' => ['required', 'string', 'max:128'],
            'verifier' => ['required', 'string', 'min:43', 'max:128'],
        ]);

        $token = DB::transaction(function () use ($data): ?array {
            $pending = DeviceRequest::query()
                ->where('code_hash', hash('sha256', $data['code']))
                ->whereNull('used_at')
                ->where('expires_at', '>', now())
                ->lockForUpdate()
                ->first();

            $challenge = rtrim(strtr(base64_encode(hash('sha256', $data['verifier'], true)), '+/', '-_'), '=');
            if ($pending === null || ! hash_equals($pending->challenge, $challenge)) {
                return null;
            }

            $pending->update(['used_at' => now()]);
            $user = $pending->user;

            return [
                'token' => $user->createToken($pending->device_name)->plainTextToken,
                'account' => ['id' => $user->id, 'email' => $user->email],
            ];
        });

        if ($token === null) {
            throw ValidationException::withMessages(['code' => 'That code can’t be used. Start again from Sift.']);
        }

        return response()->json($token);
    }
}
