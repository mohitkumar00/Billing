using BillMate.Application.Common.Behaviors;
using BillMate.Application.Common.Interfaces;
using FluentValidation;
using MediatR;
using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.DependencyInjection.Extensions;

namespace BillMate.Application;

public static class DependencyInjection
{
    public static IServiceCollection AddApplication(this IServiceCollection services)
    {
        var assembly = typeof(DependencyInjection).Assembly;
        services.AddMediatR(cfg => cfg.RegisterServicesFromAssembly(assembly));
        services.AddValidatorsFromAssembly(assembly);

        services.TryAddScoped<ITenantContext, DefaultFailClosedTenantContext>();
        services.AddTransient(typeof(IPipelineBehavior<,>), typeof(LoggingBehavior<,>));
        services.AddTransient(typeof(IPipelineBehavior<,>), typeof(PermissionBehavior<,>));
        services.AddTransient(typeof(IPipelineBehavior<,>), typeof(ValidationBehavior<,>));
        services.AddTransient(typeof(IPipelineBehavior<,>), typeof(TransactionBehavior<,>));

        return services;
    }

    private sealed class DefaultFailClosedTenantContext : ITenantContext
    {
        private int _bypassDepth;
        public Guid? BusinessId => null;
        public bool IsSuperAdmin => false;
        public bool BypassTenantFilter => _bypassDepth > 0;

        public IDisposable BeginBypass()
        {
            _bypassDepth++;
            return new Scope(this);
        }

        private sealed class Scope(DefaultFailClosedTenantContext owner) : IDisposable
        {
            private bool _disposed;
            public void Dispose()
            {
                if (_disposed) return;
                _disposed = true;
                if (owner._bypassDepth > 0) owner._bypassDepth--;
            }
        }
    }
}
