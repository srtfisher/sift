<?php

declare(strict_types=1);

use App\Models\Share;
use Inertia\Testing\AssertableInertia;

const SHARED_MEETING = '5f0c1c5e-2f0b-4d5e-9b1a-000000000002';
const SHARE_ID = 'c2hhcmUtaWQtMDAwMDAwMQ';

function syncMeeting(string $meeting = SHARED_MEETING): void
{
    test()->withHeaders(['If-Match' => '*'])
        ->putJson("/api/v1/items/{$meeting}/meta", ['sealed' => sealed(), 'generation' => 1])
        ->assertOk();
}

function share(string $id = SHARE_ID, ?string $sealed = null, string $meeting = SHARED_MEETING)
{
    return test()->putJson("/api/v1/shares/{$id}", [
        'meeting' => $meeting,
        'sealed' => $sealed ?? sealed(),
        'owner_sealed' => sealed(),
    ]);
}

test('a share can be stored, listed and revoked by its owner only', function () {
    syncingUser();
    syncMeeting();
    share()->assertNoContent();

    $list = $this->getJson('/api/v1/shares')->assertOk()->json('shares');
    expect($list)->toHaveCount(1)
        ->and($list[0]['id'])->toBe(SHARE_ID)
        ->and($list[0]['meeting'])->toBe(SHARED_MEETING)
        ->and($list[0])->toHaveKeys(['owner_sealed', 'created_at'])
        ->and($list[0])->not->toHaveKey('sealed');

    syncingUser();
    $this->getJson('/api/v1/shares')->assertExactJson(['shares' => []]);
    $this->deleteJson('/api/v1/shares/'.SHARE_ID)->assertNotFound();
    syncMeeting();
    share()->assertForbidden();
    expect(Share::count())->toBe(1);
});

test('the owner can replace a shared copy and the link stays the same', function () {
    syncingUser();
    syncMeeting();
    share();
    $newer = sealed();

    share(SHARE_ID, $newer)->assertNoContent();

    expect(Share::sole()->sealed)->toBe($newer);
});

test('the public endpoint returns sealed data without a session', function () {
    syncingUser();
    syncMeeting();
    $data = sealed();
    share(SHARE_ID, $data);
    auth()->forgetGuards();
    $this->app['auth']->guard('sanctum')->forgetUser();

    $this->getJson('/api/v1/public/shares/'.SHARE_ID)->assertOk()->assertExactJson(['sealed' => $data]);
});

test('a revoked share is a 404', function () {
    syncingUser();
    syncMeeting();
    share();

    $this->deleteJson('/api/v1/shares/'.SHARE_ID)->assertNoContent();

    $this->getJson('/api/v1/public/shares/'.SHARE_ID)->assertNotFound();
    expect(Share::count())->toBe(0);
});

test('a share needs a meeting that is on the web', function () {
    syncingUser();
    share()->assertUnprocessable();

    syncMeeting();
    $this->deleteJson('/api/v1/items/'.SHARED_MEETING);
    share()->assertUnprocessable();
});

test('share IDs and sizes are checked', function () {
    syncingUser();
    syncMeeting();

    share('short')->assertNotFound();
    share(SHARE_ID, 'not base64!')->assertUnprocessable();
    share(SHARE_ID, base64_encode(str_repeat('a', 2 * 1024 * 1024 + 1)))->assertStatus(413);
});

test('deleting a meeting removes its public links', function () {
    syncingUser();
    syncMeeting();
    share();

    $this->deleteJson('/api/v1/items/'.SHARED_MEETING)->assertOk();

    expect(Share::count())->toBe(0);
    $this->getJson('/api/v1/public/shares/'.SHARE_ID)->assertNotFound();
});

test('deleting the account removes its public links', function () {
    syncingUser();
    syncMeeting();
    share();

    $this->deleteJson('/api/v1/account')->assertNoContent();

    $this->assertDatabaseCount('shares', 0);
});

test('the public page sends no props beyond the ID and is not indexed', function () {
    $response = $this->get('/s/'.SHARE_ID);

    $response->assertOk()
        ->assertHeader('X-Robots-Tag', 'noindex')
        ->assertHeader('Referrer-Policy', 'same-origin')
        ->assertInertia(fn (AssertableInertia $page) => $page
            ->component('PublicNote')
            ->where('id', SHARE_ID)
            ->has('marketing')
            ->where('auth.user', null));
});

test('the public page never reveals whether a visitor is signed in', function () {
    $user = syncingUser();

    $this->actingAs($user)->get('/s/'.SHARE_ID)
        ->assertInertia(fn (AssertableInertia $page) => $page->where('auth.user', null));
});

test('shares need sign-in to manage', function () {
    $this->getJson('/api/v1/shares')->assertUnauthorized();
    $this->putJson('/api/v1/shares/'.SHARE_ID, [])->assertUnauthorized();
    $this->deleteJson('/api/v1/shares/'.SHARE_ID)->assertUnauthorized();
});
