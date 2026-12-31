<?php

declare(strict_types=1);

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\KeyWrap;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;

class KeyController extends Controller
{
    public function show(Request $request): JsonResponse
    {
        /** @var User $user */
        $user = $request->user();
        $wrap = $user->passphraseWrap();
        abort_if($wrap === null, 404);

        return response()->json($wrap->wrap);
    }

    public function update(Request $request): Response|JsonResponse
    {
        /** @var User $user */
        $user = $request->user();
        $wrap = $request->validate([
            'v' => ['required', 'integer', 'min:1', 'max:255'],
            'generation' => ['required', 'integer', 'min:1'],
            'kdf' => ['required', 'array:mem_kib,passes,lanes'],
            'kdf.mem_kib' => ['required', 'integer', 'min:1'],
            'kdf.passes' => ['required', 'integer', 'min:1'],
            'kdf.lanes' => ['required', 'integer', 'min:1'],
            'salt' => ['required', 'string', 'max:64'],
            'sealed' => ['required', 'string', 'max:512'],
        ]);

        $current = $user->passphraseWrap();
        if ($current !== null && $wrap['generation'] < $current->generation) {
            return response()->json(['message' => 'A newer key is already stored.', 'generation' => $current->generation], 409);
        }

        $user->keyWraps()->updateOrCreate(
            ['kind' => KeyWrap::PASSPHRASE],
            ['generation' => $wrap['generation'], 'wrap' => $wrap],
        );

        return response()->noContent();
    }
}
