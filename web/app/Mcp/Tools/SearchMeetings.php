<?php

declare(strict_types=1);

namespace App\Mcp\Tools;

use App\Ai\Access;
use Illuminate\Contracts\JsonSchema\JsonSchema;
use Illuminate\JsonSchema\Types\Type;
use Laravel\Mcp\Request;
use Laravel\Mcp\Response;
use Laravel\Mcp\Server\Attributes\Description;
use Laravel\Mcp\Server\Tool;
use Laravel\Mcp\Server\Tools\Annotations\IsReadOnly;

#[Description('Finds the owner\'s meetings, newest first. Search by words in the title or summary, by #tag, or by @person. Leave the query empty to list recent meetings.')]
#[IsReadOnly]
class SearchMeetings extends Tool
{
    protected string $name = 'search_meetings';

    public function handle(Request $request, Access $access): Response
    {
        $words = preg_split('/\s+/', mb_strtolower(trim((string) $request->get('query', ''))), flags: PREG_SPLIT_NO_EMPTY) ?: [];
        $limit = max(1, min(50, (int) $request->get('limit', 20)));

        $found = [];
        foreach ($access->notebook()->meetings() as $meeting) {
            $people = mb_strtolower(implode(' ', $meeting['attendees']));
            $tags = array_map('mb_strtolower', $meeting['tags']);
            $everything = mb_strtolower(implode(' ', [$meeting['title'], $meeting['snippet'] ?? '', $meeting['app'] ?? ''])).' '.$people.' '.implode(' ', $tags);
            foreach ($words as $word) {
                $matches = match (true) {
                    str_starts_with($word, '@') && $word !== '@' => str_contains($people, substr($word, 1)),
                    str_starts_with($word, '#') && $word !== '#' => array_any($tags, fn (string $tag): bool => str_contains($tag, substr($word, 1))),
                    default => str_contains($everything, $word),
                };
                if (! $matches) {
                    continue 2;
                }
            }
            $found[] = [
                'meeting' => $meeting['id'],
                'title' => $meeting['title'],
                'date' => $meeting['started_at'] === null ? null : gmdate('c', intdiv($meeting['started_at'], 1000)),
                'minutes' => $meeting['duration_minutes'],
                'people' => $meeting['attendees'],
                'tags' => $meeting['tags'],
                'summary' => $meeting['snippet'],
            ];
            if (count($found) === $limit) {
                break;
            }
        }

        return Response::json(['meetings' => $found]);
    }

    /**
     * @return array<string, Type>
     */
    public function schema(JsonSchema $schema): array
    {
        return [
            'query' => $schema->string()->description('Words, #tags or @people to look for. Empty lists recent meetings.'),
            'limit' => $schema->integer()->description('How many to return, up to 50. Defaults to 20.'),
        ];
    }
}
