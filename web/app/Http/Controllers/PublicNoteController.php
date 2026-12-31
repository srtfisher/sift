<?php

declare(strict_types=1);

namespace App\Http\Controllers;

use App\Models\Share;
use App\Support\NegotiatedType;
use Illuminate\Http\Request;
use Illuminate\Http\Response;
use Inertia\Inertia;
use Symfony\Component\HttpFoundation\Response as BaseResponse;

/**
 * Serves a shared note to anyone with its link: a page for people, Markdown for AI agents.
 */
class PublicNoteController extends Controller
{
    public function show(Request $request, string $share): BaseResponse
    {
        $response = match (NegotiatedType::for($request)) {
            NegotiatedType::Html => $this->page($request, $share),
            NegotiatedType::Markdown => $this->markdown($share),
            null => response("This note is available as text/html and text/markdown.\n", 406)
                ->header('Content-Type', 'text/plain; charset=utf-8'),
        };
        $response->setVary('Accept', false);

        return $response;
    }

    public function markdown(string $share): Response
    {
        $note = Share::find($share);
        $response = response($note?->document() ?? "This link is no longer available.\n", $note === null ? 404 : 200)
            ->header('Content-Type', 'text/markdown; charset=utf-8');

        return $note === null ? $response : $response->header('Link', '<'.route('share.show', $share).'>; rel="canonical"');
    }

    private function page(Request $request, string $share): BaseResponse
    {
        $note = Share::find($share);
        $markdownUrl = route('share.markdown', $share);
        $response = Inertia::render('PublicNote', [
            'id' => $share,
            'marketing' => (bool) config('sift.marketing'),
            'note' => $note?->only(['title', 'started_at', 'duration_minutes', 'markdown']),
        ])
            ->withViewData($note === null ? [] : ['title' => $note->title, 'markdownUrl' => $markdownUrl, 'document' => $note->document()])
            ->toResponse($request);

        if ($note === null) {
            return $response->setStatusCode(404);
        }
        $response->headers->set('Link', "<{$markdownUrl}>; rel=\"alternate\"; type=\"text/markdown\"");

        return $response;
    }
}
