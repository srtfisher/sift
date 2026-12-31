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

#[Description('Reads the notes of one meeting: its summary, action items and decisions. Use the meeting ID from search_meetings.')]
#[IsReadOnly]
class ReadNotes extends Tool
{
    protected string $name = 'read_notes';

    public function handle(Request $request, Access $access): Response
    {
        $notebook = $access->notebook();
        $meeting = (string) $request->get('meeting');
        $notes = $notebook->part($meeting, 'notes');
        if ($notes === null) {
            return Response::error('No meeting with that ID has notes. Find one with search_meetings.');
        }
        $typed = $notebook->part($meeting, 'my-notes');

        return Response::text($typed === null ? $notes : $notes."\n\n## What the owner typed during the call\n\n".$typed);
    }

    /**
     * @return array<string, Type>
     */
    public function schema(JsonSchema $schema): array
    {
        return ['meeting' => $schema->string()->description('The meeting ID from search_meetings.')->required()];
    }
}
