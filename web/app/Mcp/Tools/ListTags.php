<?php

declare(strict_types=1);

namespace App\Mcp\Tools;

use App\Ai\Access;
use Laravel\Mcp\Request;
use Laravel\Mcp\Response;
use Laravel\Mcp\Server\Attributes\Description;
use Laravel\Mcp\Server\Tool;
use Laravel\Mcp\Server\Tools\Annotations\IsReadOnly;

#[Description('Lists every tag the owner uses on meetings, most used first.')]
#[IsReadOnly]
class ListTags extends Tool
{
    protected string $name = 'list_tags';

    public function handle(Request $request, Access $access): Response
    {
        $counts = [];
        foreach ($access->notebook()->meetings() as $meeting) {
            foreach ($meeting['tags'] as $tag) {
                $counts[$tag] = ($counts[$tag] ?? 0) + 1;
            }
        }
        arsort($counts);

        return Response::json(['tags' => array_keys($counts)]);
    }
}
