<?php

declare(strict_types=1);

use App\Models\User;
use Inertia\Testing\AssertableInertia;

test('a new account is sent to onboarding once', function () {
    $user = User::factory()->create(['onboarded_at' => null]);

    $this->actingAs($user)->get('/notes')->assertRedirect('/welcome');
    $this->get('/welcome')->assertInertia(fn (AssertableInertia $page) => $page->component('Onboarding'));
});

test('finishing onboarding records it', function () {
    $user = User::factory()->create(['onboarded_at' => null]);

    $this->actingAs($user)->post('/welcome')->assertRedirect('/notes');

    expect($user->refresh()->onboarded_at)->not->toBeNull();
    $this->get('/notes')->assertOk();
    $this->get('/welcome')->assertOk();
});

test('an account that already syncs skips onboarding', function () {
    $user = User::factory()->create(['onboarded_at' => null]);
    $user->keyWraps()->create(['kind' => 'passphrase', 'generation' => 1, 'wrap' => keyWrap()]);

    $this->actingAs($user)->get('/notes')->assertOk();
});

test('onboarding needs sign-in', function () {
    $this->get('/welcome')->assertRedirect('/login');
});

test('connecting a Mac is not interrupted by onboarding', function () {
    $user = User::factory()->create(['onboarded_at' => null]);

    $this->actingAs($user)->get('/devices/connect?name=Mac&challenge='.str_repeat('a', 43))->assertOk();
});
