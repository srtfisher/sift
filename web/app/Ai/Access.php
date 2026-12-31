<?php

declare(strict_types=1);

namespace App\Ai;

use App\Models\AiAppUser;
use App\Models\AiGrant;
use App\Models\User;
use App\Support\Seal;
use Illuminate\Auth\Access\AuthorizationException;
use Laravel\Passport\AccessToken;

/**
 * Turns the AI app making a request into the notebook it was granted, or refuses.
 */
class Access
{
    public function notebook(): Notebook
    {
        $secret = ServerKey::secret();
        $caller = auth('ai')->user();
        $token = $caller instanceof AiAppUser ? $caller->token() : null;
        $clientId = $token instanceof AccessToken ? $token->oauth_client_id : null;
        if ($secret === null || ! $caller instanceof AiAppUser || ! is_string($clientId)) {
            throw new AuthorizationException('AI apps are not connected to this account.');
        }

        $grant = AiGrant::where('user_id', $caller->id)->where('client_id', $clientId)->first();
        if ($grant === null) {
            throw new AuthorizationException('This app’s access was removed. Connect it again from Sift on the web.');
        }
        $grant->forceFill(['last_used_at' => now()])->save();

        return new Notebook(
            User::findOrFail($caller->id),
            Seal::openForServer((string) base64_decode($grant->sealed_key, true), $secret),
        );
    }
}
