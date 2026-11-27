using System.Diagnostics;
using CineVerse.Application.Common.Exceptions;
using CineVerse.Application.Common.Interfaces;
using MediatR;
using Microsoft.Extensions.Logging;

namespace CineVerse.Application.Common.Behaviours;

/// <summary>
/// MediatR pipeline behaviour (Lab 7-8): аудит усіх операцій, що змінюють стан (запити, назва яких
/// закінчується на "Command"). Для кожної фіксується: ЩО (назва команди), ХТО (UserId, роль),
/// РЕЗУЛЬТАТ (success / denied) і тривалість. Тіло команди НЕ логується навмисно — воно може
/// містити паролі, токени, платіжні дані. IP-адреса та CorrelationId додаються автоматично
/// через Serilog LogContext (див. CorrelationIdMiddleware).
/// </summary>
public class AuditBehaviour<TRequest, TResponse> : IPipelineBehavior<TRequest, TResponse>
    where TRequest : IRequest<TResponse>
{
    private readonly ILogger<AuditBehaviour<TRequest, TResponse>> _logger;
    private readonly ICurrentUserService _currentUser;

    public AuditBehaviour(ILogger<AuditBehaviour<TRequest, TResponse>> logger, ICurrentUserService currentUser)
    {
        _logger = logger;
        _currentUser = currentUser;
    }

    public async Task<TResponse> Handle(TRequest request, RequestHandlerDelegate<TResponse> next, CancellationToken cancellationToken)
    {
        var command = typeof(TRequest).Name;
        if (!command.EndsWith("Command", StringComparison.Ordinal))
        {
            return await next();
        }

        var actorId = _currentUser.UserId?.ToString() ?? "anonymous";
        var role = _currentUser.Role ?? "none";
        var stopwatch = Stopwatch.StartNew();

        try
        {
            var response = await next();
            _logger.LogInformation(
                "AUDIT {Command} result=success actor={ActorId} role={Role} durationMs={DurationMs}",
                command, actorId, role, stopwatch.ElapsedMilliseconds);
            return response;
        }
        catch (Exception ex) when (ex is ValidationException or AuthenticationException or NotFoundException
                                       or ConflictException or UnauthorizedAccessException)
        {
            // Очікувані відмови: помилка валідації, невірні облікові дані, немає прав, конфлікт.
            _logger.LogWarning(
                "AUDIT {Command} result=denied reason={Reason} actor={ActorId} role={Role} durationMs={DurationMs}",
                command, ex.GetType().Name, actorId, role, stopwatch.ElapsedMilliseconds);
            throw;
        }
    }
}
