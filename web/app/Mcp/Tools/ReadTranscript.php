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

#[Description('Reads the transcript of one meeting, a page at a time. Use it only when the notes don\'t answer the question.')]
#[IsReadOnly]
class ReadTranscript extends Tool
{
    private const PAGE_BYTES = 20000;

    protected string $name = 'read_transcript';

    public function handle(Request $request, Access $access): Response
    {
        $transcript = $access->notebook()->part((string) $request->get('meeting'), 'transcript');
        if ($transcript === null) {
            return Response::error('No meeting with that ID has a transcript. Find one with search_meetings.');
        }

        $page = max(1, (int) $request->get('page', 1));
        $pages = max(1, (int) ceil(strlen($transcript) / self::PAGE_BYTES));
        if ($page > $pages) {
            return Response::error("This transcript has {$pages} pages.");
        }
        $text = mb_strcut($transcript, ($page - 1) * self::PAGE_BYTES, self::PAGE_BYTES);

        return Response::text($pages === 1 ? $text : "Page {$page} of {$pages}\n\n".$text);
    }

    /**
     * @return array<string, Type>
     */
    public function schema(JsonSchema $schema): array
    {
        return [
            'meeting' => $schema->string()->description('The meeting ID from search_meetings.')->required(),
            'page' => $schema->integer()->description('Which page to read, starting at 1.'),
        ];
    }
}
