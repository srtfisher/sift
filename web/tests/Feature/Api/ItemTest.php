<?php

declare(strict_types=1);

use App\Models\Part;
use App\Models\User;
use Laravel\Sanctum\Sanctum;

const MEETING = '5f0c1c5e-2f0b-4d5e-9b1a-000000000002';
const OTHER_MEETING = '5f0c1c5e-2f0b-4d5e-9b1a-000000000003';

function push(string $part = 'notes', string $match = '*', ?string $sealed = null, array $headers = [], string $meeting = MEETING)
{
    return test()->withHeaders(['If-Match' => $match, ...$headers])
        ->putJson("/api/v1/items/{$meeting}/{$part}", ['sealed' => $sealed ?? sealed(), 'generation' => 1]);
}

test('a new part is stored at version 1 and read back unchanged', function () {
    syncingUser();
    $data = sealed(100);

    push('notes', '*', $data)->assertOk()->assertExactJson(['version' => 1, 'meeting_version' => 1]);

    $this->getJson('/api/v1/items/'.MEETING.'/notes')
        ->assertOk()->assertExactJson(['version' => 1, 'generation' => 1, 'sealed' => $data]);
});

test('a push with the current version replaces the part', function () {
    syncingUser();
    push();
    $data = sealed();

    push('notes', '1', $data)->assertOk()->assertJson(['version' => 2]);

    $this->getJson('/api/v1/items/'.MEETING.'/notes')->assertJson(['version' => 2, 'sealed' => $data]);
});

test('a push with a stale version is refused and told the current one', function () {
    syncingUser();
    push();
    push('notes', '1');

    push('notes', '1')->assertStatus(412)->assertJson(['version' => 2]);
    push('notes', '*')->assertStatus(412)->assertJson(['version' => 2]);
    push('transcript', '4')->assertStatus(412)->assertJson(['version' => 0]);
});

test('a push needs If-Match', function () {
    syncingUser();

    $this->putJson('/api/v1/items/'.MEETING.'/notes', ['sealed' => sealed(), 'generation' => 1])->assertStatus(428);
});

test('only the four part names and real UUIDs are accepted', function () {
    syncingUser();

    push('audio')->assertUnprocessable();
    foreach (['meta', 'notes', 'transcript', 'my-notes'] as $part) {
        push($part)->assertOk();
    }
    $this->withHeaders(['If-Match' => '*'])
        ->putJson('/api/v1/items/not-a-uuid/notes', ['sealed' => sealed(), 'generation' => 1])
        ->assertNotFound();
});

test('sealed data must be base64 and at most 2 MB', function () {
    syncingUser();

    push('notes', '*', 'not base64!')->assertUnprocessable();
    push('notes', '*', '')->assertUnprocessable();
    push('notes', '*', base64_encode(str_repeat('a', 2 * 1024 * 1024)))->assertOk();
    push('transcript', '*', base64_encode(str_repeat('a', 2 * 1024 * 1024 + 1)))->assertStatus(413);
});

test('an account cannot store more than its limit', function () {
    $user = syncingUser();
    config(['sift.account_bytes' => 300]);

    push('notes', '*', sealed(200))->assertOk();
    push('transcript', '*', sealed(101))->assertStatus(507);
    push('transcript', '*', sealed(100))->assertOk();
    push('notes', '1', sealed(200))->assertOk();

    $this->getJson('/api/v1/account')->assertJson(['bytes_used' => 300, 'bytes_limit' => 300]);
});

test('usage counts sealed sizes', function () {
    syncingUser();
    push('notes', '*', sealed(120));
    push('meta', '*', sealed(30));

    $this->getJson('/api/v1/account')->assertJson(['bytes_used' => 150]);
});

test('a push needs a key and a generation that is not older than it', function () {
    $user = User::factory()->create();
    Sanctum::actingAs($user);
    push()->assertConflict();

    $user->keyWraps()->create(['kind' => 'passphrase', 'generation' => 2, 'wrap' => keyWrap(2)]);
    push()->assertConflict()->assertJson(['generation' => 2]);

    $this->withHeaders(['If-Match' => '*'])
        ->putJson('/api/v1/items/'.MEETING.'/notes', ['sealed' => sealed(), 'generation' => 2])
        ->assertOk();
});

test('the list shows every meeting, part and tombstone without the sealed data', function () {
    syncingUser();
    push('meta');
    push('notes');
    push('notes', '1');
    push('meta', '*', null, [], OTHER_MEETING);
    $this->deleteJson('/api/v1/items/'.OTHER_MEETING);

    $response = $this->getJson('/api/v1/items')->assertOk();

    expect($response->json('meetings'))->toHaveCount(2)
        ->and($response->getContent())->not->toContain('sealed');
    $first = collect($response->json('meetings'))->firstWhere('id', MEETING);
    expect($first['deleted_at'])->toBeNull()
        ->and($first['version'])->toBe(1)
        ->and(collect($first['parts'])->pluck('version', 'part')->all())->toBe(['meta' => 1, 'notes' => 2]);
    $second = collect($response->json('meetings'))->firstWhere('id', OTHER_MEETING);
    expect($second['deleted_at'])->not->toBeNull()->and($second['parts'])->toBe([])->and($second['version'])->toBe(2);
});

test('metas returns the sealed meta of every meeting that is not deleted', function () {
    syncingUser();
    $meta = sealed();
    push('meta', '*', $meta);
    push('notes');
    push('meta', '*', null, [], OTHER_MEETING);
    $this->deleteJson('/api/v1/items/'.OTHER_MEETING);

    $this->getJson('/api/v1/metas')->assertOk()->assertExactJson([
        'metas' => [['meeting' => MEETING, 'version' => 1, 'generation' => 1, 'sealed' => $meta]],
    ]);
});

test('deleting a meeting removes its parts and leaves a tombstone', function () {
    syncingUser();
    push('meta');
    push('notes');

    $this->deleteJson('/api/v1/items/'.MEETING)->assertOk()->assertExactJson(['meeting_version' => 2]);
    $this->deleteJson('/api/v1/items/'.MEETING)->assertOk()->assertExactJson(['meeting_version' => 2]);

    expect(Part::count())->toBe(0);
    $this->getJson('/api/v1/items/'.MEETING.'/notes')->assertStatus(410);
});

test('deleting a meeting the server never saw still leaves a tombstone', function () {
    syncingUser();

    $this->deleteJson('/api/v1/items/'.MEETING)->assertOk()->assertExactJson(['meeting_version' => 1]);

    push()->assertStatus(410);
});

test('a push to a tombstoned meeting is refused', function () {
    syncingUser();
    push();
    $this->deleteJson('/api/v1/items/'.MEETING);

    push('notes', '*')->assertStatus(410)->assertJson(['meeting_version' => 2]);
    push('notes', '*', null, ['X-Sift-Revive' => '1'])->assertStatus(410);

    expect(Part::count())->toBe(0);
});

test('a revive with the tombstone version restores the meeting', function () {
    syncingUser();
    push();
    $this->deleteJson('/api/v1/items/'.MEETING);

    push('notes', '*', null, ['X-Sift-Revive' => '2'])->assertOk()->assertExactJson(['version' => 1, 'meeting_version' => 3]);
    push('meta', '*')->assertOk();

    $this->getJson('/api/v1/items')->assertJsonPath('meetings.0.deleted_at', null);
});

test('a user cannot read or write another user\'s parts', function () {
    syncingUser();
    push('meta');
    push('notes');

    syncingUser();
    $this->getJson('/api/v1/items/'.MEETING.'/notes')->assertNotFound();
    $this->getJson('/api/v1/items')->assertExactJson(['meetings' => []]);
    $this->getJson('/api/v1/metas')->assertExactJson(['metas' => []]);
    push('notes', '1')->assertStatus(412)->assertJson(['version' => 0]);
    push('notes', '*')->assertOk()->assertJson(['version' => 1]);

    expect(Part::count())->toBe(3);
});

test('parts need sign-in', function () {
    $this->getJson('/api/v1/items')->assertUnauthorized();
    $this->putJson('/api/v1/items/'.MEETING.'/notes', [])->assertUnauthorized();
    $this->deleteJson('/api/v1/items/'.MEETING)->assertUnauthorized();
});

test('deleting the account removes its key, meetings and parts', function () {
    $user = syncingUser();
    push();
    $this->deleteJson('/api/v1/items/'.OTHER_MEETING);

    $this->deleteJson('/api/v1/account')->assertNoContent();

    foreach (['users', 'key_wraps', 'meetings', 'parts', 'device_requests'] as $table) {
        $this->assertDatabaseCount($table, 0);
    }
});
