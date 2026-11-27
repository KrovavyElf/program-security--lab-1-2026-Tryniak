using Serilog.Context;

namespace CineVerse.WebApi.Middleware;

/// <summary>
/// Lab 7-8: наскрізний ідентифікатор запиту. Приймає X-Correlation-ID від клієнта/проксі (лише безпечні
/// символи, до 64 знаків) або генерує новий, повертає його у відповіді та додає разом з IP клієнта до
/// кожного запису журналу цього запиту. Дозволяє зіставити події різних журналів (як у розслідуванні Libraxis).
/// </summary>
public class CorrelationIdMiddleware
{
    public const string HeaderName = "X-Correlation-ID";
    private readonly RequestDelegate _next;

    public CorrelationIdMiddleware(RequestDelegate next) => _next = next;

    public async Task InvokeAsync(HttpContext context)
    {
        var id = context.Request.Headers[HeaderName].FirstOrDefault();
        if (!IsValid(id))
        {
            id = Guid.NewGuid().ToString("N");
        }

        context.TraceIdentifier = id!;
        context.Response.Headers[HeaderName] = id;

        using (LogContext.PushProperty("CorrelationId", id))
        using (LogContext.PushProperty("ClientIp", context.Connection.RemoteIpAddress?.ToString()))
        {
            await _next(context);
        }
    }

    private static bool IsValid(string? value)
        => !string.IsNullOrWhiteSpace(value)
           && value.Length <= 64
           && value.All(c => char.IsAsciiLetterOrDigit(c) || c is '-' or '_');
}
