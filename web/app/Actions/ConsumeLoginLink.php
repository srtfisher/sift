<?php

declare(strict_types=1);

namespace App\Actions;

use App\Models\LoginLink;
use App\Models\User;
use Illuminate\Support\Facades\DB;

class ConsumeLoginLink
{
    /**
     * Uses up the link and returns its account, creating the account on first sign-in.
     *
     * @return array{User, string|null}|null
     */
    public function handle(string $token): ?array
    {
        return DB::transaction(function () use ($token): ?array {
            $link = LoginLink::findUsable($token);
            if ($link === null) {
                return null;
            }

            $claimed = LoginLink::whereKey($link->getKey())->whereNull('used_at')->update(['used_at' => now()]);
            if ($claimed !== 1) {
                return null;
            }

            return [User::firstOrCreate(['email' => $link->email]), $link->intended];
        });
    }
}
