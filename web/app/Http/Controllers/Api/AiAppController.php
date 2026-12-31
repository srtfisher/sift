<?php

declare(strict_types=1);

namespace App\Http\Controllers\Api;

use App\Ai\ServerKey;
use App\Http\Controllers\Controller;
use App\Models\AiGrant;
use App\Models\User;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\Support\Facades\DB;
use Laravel\Passport\Client;

/**
 * The AI apps an account has connected. Connecting one hands this server a sealed copy
 * of the account's key for that app; removing it deletes the copy and the app's tokens.
 */
class AiAppController extends Controller
{
    public function index(Request $request): JsonResponse
    {
        /** @var User $user */
        $user = $request->user();

        return response()->json([
            'enabled' => ServerKey::enabled(),
            'apps' => AiGrant::where('user_id', $user->id)->orderBy('id')->get()->map(fn (AiGrant $grant) => [
                'client' => $grant->client_id,
                'name' => $grant->client_name,
                'last_used_at' => $grant->last_used_at?->toIso8601String(),
                'connected_at' => $grant->created_at?->toIso8601String(),
            ]),
        ]);
    }

    public function update(Request $request, string $client): Response
    {
        abort_unless(ServerKey::enabled(), 404);
        /** @var User $user */
        $user = $request->user();
        $data = $request->validate(['sealed_key' => ['required', 'string', 'max:512']]);

        $bytes = base64_decode($data['sealed_key'], true);
        abort_if($bytes === false || strlen($bytes) !== SODIUM_CRYPTO_BOX_SEALBYTES + 32, 422, 'That is not a key sealed for this server.');
        $app = Client::find($client);
        abort_if($app === null || $app->revoked, 404);

        AiGrant::updateOrCreate(
            ['user_id' => $user->id, 'client_id' => $client],
            ['client_name' => $app->name, 'sealed_key' => $data['sealed_key']],
        );

        return response()->noContent();
    }

    public function destroy(Request $request, string $client): Response
    {
        /** @var User $user */
        $user = $request->user();
        self::disconnect($user->id, $client);

        return response()->noContent();
    }

    /** Removes the key copy and every token one app holds for one account. */
    public static function disconnect(string $userId, ?string $client = null): void
    {
        DB::transaction(function () use ($userId, $client): void {
            $tokens = DB::table('oauth_access_tokens')->where('user_id', $userId)
                ->when($client !== null, fn ($query) => $query->where('client_id', $client));
            DB::table('oauth_refresh_tokens')->whereIn('access_token_id', (clone $tokens)->select('id'))->delete();
            $tokens->delete();
            DB::table('oauth_auth_codes')->where('user_id', $userId)
                ->when($client !== null, fn ($query) => $query->where('client_id', $client))->delete();
            AiGrant::where('user_id', $userId)
                ->when($client !== null, fn ($query) => $query->where('client_id', $client))->delete();
        });
    }
}
