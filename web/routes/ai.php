<?php

declare(strict_types=1);

use App\Mcp\Servers\SiftServer;
use Laravel\Mcp\Facades\Mcp;

Mcp::oauthRoutes();

Mcp::web('/mcp', SiftServer::class)->middleware(['auth:ai', 'throttle:120,1']);
