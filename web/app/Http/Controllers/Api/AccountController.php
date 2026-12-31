<?php

declare(strict_types=1);

namespace App\Http\Controllers\Api;

use App\Actions\DeleteAccount;
use App\Http\Controllers\Controller;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\Support\Facades\Auth;
use Laravel\Passkeys\Passkey;

class AccountController extends Controller
{
    public function show(Request $request): JsonResponse
    {
        /** @var User $user */
        $user = $request->user();
        $wrap = $user->passphraseWrap();

        return response()->json([
            'id' => $user->id,
            'email' => $user->email,
            'has_key' => $wrap !== null,
            'generation' => $wrap?->generation,
            'bytes_used' => $user->bytesUsed(),
            'bytes_limit' => (int) config('sift.account_bytes'),
        ]);
    }

    public function passkeys(Request $request): JsonResponse
    {
        /** @var User $user */
        $user = $request->user();

        return response()->json(['passkeys' => $user->passkeys()->orderBy('id')->get()->map(fn (Passkey $passkey) => [
            'id' => $passkey->id,
            'name' => $passkey->name,
            'last_used_at' => $passkey->last_used_at?->toIso8601String(),
        ])]);
    }

    public function destroy(Request $request, DeleteAccount $delete): Response
    {
        /** @var User $user */
        $user = $request->user();
        $delete->handle($user);

        Auth::guard('web')->logout();
        if ($request->hasSession()) {
            $request->session()->invalidate();
            $request->session()->regenerateToken();
        }

        return response()->noContent();
    }
}
