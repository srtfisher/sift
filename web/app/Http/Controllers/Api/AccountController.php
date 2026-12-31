<?php

declare(strict_types=1);

namespace App\Http\Controllers\Api;

use App\Actions\DeleteAccount;
use App\Http\Controllers\Controller;
use App\Models\User;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Illuminate\Support\Facades\Auth;

class AccountController extends Controller
{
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
