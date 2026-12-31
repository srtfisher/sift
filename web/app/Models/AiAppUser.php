<?php

declare(strict_types=1);

namespace App\Models;

use Illuminate\Database\Eloquent\Concerns\HasUuids;
use Illuminate\Foundation\Auth\User as Authenticatable;
use Laravel\Passport\Contracts\OAuthenticatable;
use Laravel\Passport\HasApiTokens;

/**
 * The same account as User, seen through an AI app's OAuth token. It is a separate class
 * because the Mac's device tokens and an AI app's tokens come from different libraries
 * whose traits can't share one model.
 *
 * @property string $id
 * @property string $email
 */
class AiAppUser extends Authenticatable implements OAuthenticatable
{
    use HasApiTokens;
    use HasUuids;

    protected $table = 'users';
}
