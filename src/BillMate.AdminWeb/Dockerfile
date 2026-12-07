FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /src

COPY Directory.Build.props nuget.config ./
COPY src/BillMate.Domain/BillMate.Domain.csproj src/BillMate.Domain/
COPY src/BillMate.Application/BillMate.Application.csproj src/BillMate.Application/
COPY src/BillMate.AdminWeb/BillMate.AdminWeb.csproj src/BillMate.AdminWeb/

RUN dotnet restore src/BillMate.AdminWeb/BillMate.AdminWeb.csproj

COPY src/BillMate.Domain/ src/BillMate.Domain/
COPY src/BillMate.Application/ src/BillMate.Application/
COPY src/BillMate.AdminWeb/ src/BillMate.AdminWeb/

RUN dotnet publish src/BillMate.AdminWeb/BillMate.AdminWeb.csproj -c Release -o /app/publish --no-restore

FROM mcr.microsoft.com/dotnet/aspnet:10.0 AS runtime
WORKDIR /app
EXPOSE 8080
ENV ASPNETCORE_URLS=http://+:8080
COPY --from=build /app/publish .
USER $APP_UID
ENTRYPOINT ["dotnet", "BillMate.AdminWeb.dll"]
