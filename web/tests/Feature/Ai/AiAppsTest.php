<?php

declare(strict_types=1);

use App\Mcp\Servers\SiftServer;
use App\Mcp\Tools\ListTags;
use App\Mcp\Tools\ReadNotes;
use App\Mcp\Tools\ReadTranscript;
use App\Mcp\Tools\SearchMeetings;
use App\Models\AiAppUser;
use App\Models\AiGrant;
use App\Models\User;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;
use Inertia\Testing\AssertableInertia;
use Laravel\Passport\ClientRepository;
use Laravel\Passport\Passport;

const AI_MEETING = '5f0c1c5e-2f0b-4d5e-9b1a-0000000000a1';
const AI_OTHER = '5f0c1c5e-2f0b-4d5e-9b1a-0000000000a2';

beforeEach(function () {
    $this->secret = random_bytes(32);
    config(['sift.ai_secret_key' => base64_encode($this->secret)]);
    $this->masterKey = random_bytes(32);
});

/** An account with two synced meetings, sealed under the test's master key. */
function accountWithMeetings(string $masterKey): User
{
    $user = syncingUser();
    $put = fn (string $meeting, string $part, string $text) => test()->withHeaders(['If-Match' => '*'])
        ->putJson("/api/v1/items/{$meeting}/{$part}", ['sealed' => sealForTest($masterKey, $user->id, $meeting, $part, $text), 'generation' => 1])
        ->assertOk();

    $put(AI_MEETING, 'meta', json_encode([
        'title' => 'Northwind website launch', 'started_at' => 1798740000000, 'duration_minutes' => 32, 'app' => 'Zoom',
        'attendees' => [['name' => 'Priya Shah', 'email' => 'priya@example.com'], ['name' => 'Marcus Lane']],
        'tags' => ['northwind', 'launch'], 'has_open_items' => true, 'snippet' => 'The launch moves to Friday.',
    ]));
    $put(AI_MEETING, 'notes', "The launch moves to Friday.\n\n## Decisions\n\n- Launch on Friday\n");
    $put(AI_MEETING, 'transcript', "**Priya Shah** 0:08\nAre we still on for Friday?\n");
    $put(AI_OTHER, 'meta', json_encode([
        'title' => 'Daily standup', 'started_at' => 1798826400000, 'attendees' => [['name' => 'Sam Reyes']], 'tags' => ['team', 'launch'],
    ]));
    $put(AI_OTHER, 'notes', "Search is ready to try.\n");

    return $user;
}

/** Connects an AI app to the account the way the consent page does, and acts as that app. */
function connectedApp(User $user, string $masterKey, string $secret): string
{
    $client = app(ClientRepository::class)->createAuthorizationCodeGrantClient('Claude', ['https://claude.example/callback'], false);
    $sealed = base64_encode(sodium_crypto_box_seal($masterKey, sodium_crypto_box_publickey_from_secretkey($secret)));
    test()->actingAs($user)->putJson("/api/v1/ai-apps/{$client->getKey()}", ['sealed_key' => $sealed])->assertNoContent();

    Passport::actingAs(AiAppUser::findOrFail($user->id), ['mcp:use'], 'ai');
    auth('ai')->user()->token()->oauth_client_id = $client->getKey();

    return (string) $client->getKey();
}

test('a connected app searches meetings by words, tags and people', function () {
    connectedApp(accountWithMeetings($this->masterKey), $this->masterKey, $this->secret);

    SiftServer::tool(SearchMeetings::class, [])
        ->assertOk()->assertSee('Daily standup')->assertSee('Northwind website launch');
    SiftServer::tool(SearchMeetings::class, ['query' => 'friday'])
        ->assertSee('Northwind website launch')->assertDontSee('Daily standup');
    SiftServer::tool(SearchMeetings::class, ['query' => '#team'])->assertSee('Daily standup')->assertDontSee('Northwind');
    SiftServer::tool(SearchMeetings::class, ['query' => '@priya'])->assertSee('Northwind')->assertDontSee('Daily standup');
    SiftServer::tool(SearchMeetings::class, ['query' => 'nothing-matches-this'])->assertDontSee('Northwind');
});

test('a connected app reads notes, transcripts and tags', function () {
    connectedApp(accountWithMeetings($this->masterKey), $this->masterKey, $this->secret);

    SiftServer::tool(ReadNotes::class, ['meeting' => AI_MEETING])->assertOk()->assertSee('Launch on Friday');
    SiftServer::tool(ReadTranscript::class, ['meeting' => AI_MEETING])->assertOk()->assertSee('Are we still on for Friday?');
    SiftServer::tool(ReadTranscript::class, ['meeting' => AI_OTHER])->assertHasErrors();
    SiftServer::tool(ReadNotes::class, ['meeting' => 'no-such-meeting'])->assertHasErrors();
    SiftServer::tool(ListTags::class, [])->assertSee('launch')->assertSee('northwind')->assertSee('team');
});

test('using an app records when, and nothing it read is stored', function () {
    $user = accountWithMeetings($this->masterKey);
    connectedApp($user, $this->masterKey, $this->secret);

    SiftServer::tool(ReadNotes::class, ['meeting' => AI_MEETING])->assertOk();

    expect(AiGrant::sole()->last_used_at)->not->toBeNull();
    foreach (['ai_grants', 'parts', 'meetings', 'cache', 'sessions'] as $table) {
        expect(json_encode(DB::table($table)->get()))->not->toContain('Launch on Friday');
    }
});

test('an app whose access was removed reads nothing', function () {
    $user = accountWithMeetings($this->masterKey);
    $client = connectedApp($user, $this->masterKey, $this->secret);

    $this->actingAs($user)->deleteJson("/api/v1/ai-apps/{$client}")->assertNoContent();

    expect(AiGrant::count())->toBe(0);
    SiftServer::tool(ReadNotes::class, ['meeting' => AI_MEETING])->assertHasErrors();
});

test('an app connected to one account cannot read another', function () {
    accountWithMeetings($this->masterKey);
    $other = User::factory()->create();
    $other->keyWraps()->create(['kind' => 'passphrase', 'generation' => 1, 'wrap' => keyWrap()]);
    connectedApp($other, random_bytes(32), $this->secret);

    SiftServer::tool(SearchMeetings::class, [])->assertOk()->assertDontSee('Northwind');
    SiftServer::tool(ReadNotes::class, ['meeting' => AI_MEETING])->assertHasErrors();
});

test('with no server key, AI apps are off', function () {
    $user = accountWithMeetings($this->masterKey);
    $client = app(ClientRepository::class)->createAuthorizationCodeGrantClient('Claude', ['https://claude.example/callback'], false);
    config(['sift.ai_secret_key' => null]);

    $this->actingAs($user)->getJson('/api/v1/ai-apps')->assertOk()->assertJson(['enabled' => false, 'apps' => []]);
    $this->putJson("/api/v1/ai-apps/{$client->getKey()}", ['sealed_key' => base64_encode(random_bytes(80))])->assertNotFound();
});

test('a grant needs a key sealed for a real app', function () {
    $user = accountWithMeetings($this->masterKey);
    $this->actingAs($user);

    $this->putJson('/api/v1/ai-apps/5f0c1c5e-2f0b-4d5e-9b1a-00000000ffff', ['sealed_key' => base64_encode(random_bytes(80))])->assertNotFound();
    $client = app(ClientRepository::class)->createAuthorizationCodeGrantClient('Claude', ['https://claude.example/callback'], false);
    $this->putJson("/api/v1/ai-apps/{$client->getKey()}", ['sealed_key' => base64_encode('too short')])->assertUnprocessable();
    $this->putJson("/api/v1/ai-apps/{$client->getKey()}", ['sealed_key' => base64_encode(random_bytes(80))])->assertNoContent();

    $this->getJson('/api/v1/ai-apps')->assertJsonPath('apps.0.name', 'Claude')->assertJsonPath('enabled', true);
    $this->getJson('/api/v1/account')->assertJsonPath('ai_apps', ['Claude']);
});

test('the MCP endpoint turns away a caller with no token', function () {
    $this->postJson('/mcp', ['jsonrpc' => '2.0', 'id' => 1, 'method' => 'tools/list'])
        ->assertUnauthorized()
        ->assertHeader('WWW-Authenticate');
});

test('an AI app can register itself and is sent to our consent page', function () {
    Artisan::call('passport:keys', ['--force' => true]);
    $user = accountWithMeetings($this->masterKey);

    $client = $this->postJson('/oauth/register', [
        'client_name' => 'Claude', 'redirect_uris' => ['https://claude.example/callback'],
    ])->assertSuccessful()->json();

    $this->actingAs($user, 'web')->get('/oauth/authorize?'.http_build_query([
        'client_id' => $client['client_id'], 'redirect_uri' => 'https://claude.example/callback', 'response_type' => 'code',
        'scope' => 'mcp:use', 'state' => 'xyz', 'code_challenge' => rtrim(strtr(base64_encode(hash('sha256', 'verifier', true)), '+/', '-_'), '='),
        'code_challenge_method' => 'S256',
    ]))->assertOk()->assertInertia(fn (AssertableInertia $page) => $page
        ->component('ApproveAiApp')
        ->where('client.name', 'Claude')
        ->where('state', 'xyz')
        ->where('serverKey', base64_encode(sodium_crypto_box_publickey_from_secretkey($this->secret)))
        ->has('authToken'));
});

test('deleting the account removes its AI apps and their tokens', function () {
    $user = accountWithMeetings($this->masterKey);
    connectedApp($user, $this->masterKey, $this->secret);

    $this->actingAs($user)->deleteJson('/api/v1/account')->assertNoContent();

    $this->assertDatabaseCount('ai_grants', 0);
    $this->assertDatabaseCount('oauth_access_tokens', 0);
});
