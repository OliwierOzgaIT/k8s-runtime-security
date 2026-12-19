@echo off
setlocal
kubectl apply -f manifests/namespace.yml
rem The Secret gets random values. They are not saved in a file and not printed.
set DB_PASSWORD=
set API_KEY=
for /f %%v in ('powershell -NoProfile -Command "$b = New-Object byte[] 16; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); [BitConverter]::ToString($b) -replace '-'"') do set DB_PASSWORD=%%v
for /f %%v in ('powershell -NoProfile -Command "$b = New-Object byte[] 16; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b); [BitConverter]::ToString($b) -replace '-'"') do set API_KEY=%%v
if "%DB_PASSWORD%"=="" (echo Could not create random values for the Secret. & exit /b 1)
if "%API_KEY%"=="" (echo Could not create random values for the Secret. & exit /b 1)
kubectl create secret generic app-secret -n secure-app --from-literal=DB_PASSWORD=%DB_PASSWORD% --from-literal=API_KEY=%API_KEY%
kubectl apply -f manifests/rbac.yml
kubectl apply -f manifests/configmap.yml
kubectl apply -f manifests/deployment.yml
kubectl apply -f manifests/service.yml
kubectl apply -f manifests/networkpolicy.yml
kubectl apply -f manifests/hpa.yml
echo.
echo Done. Check status:
kubectl get all -n secure-app
