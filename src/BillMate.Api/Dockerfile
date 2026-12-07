FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src

COPY Directory.Build.props nuget.config ./
COPY src/BillMate.Domain/BillMate.Domain.csproj src/BillMate.Domain/
COPY src/BillMate.Application/BillMate.Application.csproj src/BillMate.Application/
COPY src/BillMate.Infrastructure/BillMate.Infrastructure.csproj src/BillMate.Infrastructure/
COPY src/BillMate.Api/BillMate.Api.csproj src/BillMate.Api/

RUN dotnet restore src/BillMate.Api/BillMate.Api.csproj

COPY src/BillMate.Domain/ src/BillMate.Domain/
COPY src/BillMate.Application/ src/BillMate.Application/
COPY src/BillMate.Infrastructure/ src/BillMate.Infrastructure/
COPY src/BillMate.Api/ src/BillMate.Api/

RUN dotnet publish src/BillMate.Api/BillMate.Api.csproj -c Release -o /app/publish --no-restore

FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS runtime
WORKDIR /app
EXPOSE 8080
ENV ASPNETCORE_URLS=http://+:8080
COPY --from=build /app/publish .
RUN mkdir -p /app/Uploads /app/Logs && chown -R $APP_UID:$APP_UID /app
USER $APP_UID
ENTRYPOINT ["dotnet", "BillMate.Api.dll"]
