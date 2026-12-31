<?php

declare(strict_types=1);

namespace App\Actions;

use App\Http\Controllers\Api\AiAppController;
use App\Models\LoginLink;
use App\Models\User;
use Illuminate\Support\Facades\DB;

class DeleteAccount
{
    /**
     * Removes the account and everything stored for it, at once and for good.
     */
    public function handle(User $user): void
    {
        DB::transaction(function () use ($user): void {
            $user->tokens()->delete();
            AiAppController::disconnect($user->id);
            LoginLink::where('email', $user->email)->delete();
            DB::table('sessions')->where('user_id', $user->id)->delete();
            $user->delete();
        });
    }
}
