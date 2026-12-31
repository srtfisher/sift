<?php

declare(strict_types=1);

use App\Models\User;
use Inertia\Testing\AssertableInertia;

test('the library page carries no note content in its props', function () {
    $user = syncingUser();
    $this->withHeaders(['If-Match' => '*'])
        ->putJson('/api/v1/items/5f0c1c5e-2f0b-4d5e-9b1a-000000000002/meta', ['sealed' => 'c2VhbGVkLW1ldGE=', 'generation' => 1])
        ->assertOk();

    $this->actingAs($user)->get('/notes')->assertInertia(fn (AssertableInertia $page) => $page
        ->component('Library')
        ->where('auth.user.email', $user->email)
        ->missing('meetings')
        ->missing('metas'))
        ->assertDontSee('c2VhbGVkLW1ldGE');
});

test('a page of this site can call the API with its session', function () {
    $user = User::factory()->create();

    $this->actingAs($user)
        ->withHeaders(['Referer' => config('app.url').'/notes'])
        ->getJson('/api/v1/account')
        ->assertOk()
        ->assertJson(['email' => $user->email]);
});
