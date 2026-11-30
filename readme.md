# Evaluación de Orquestación Autónoma Cloud-Edge-Orbit: KubeEdge vs. K3s bajo Enlaces LEO Intermitentes

Proyecto final de la asignatura **Computación de Altas Prestaciones (CAP)** — Escuela Politécnica Superior, Universidad Autónoma de Madrid (Curso 2026/27).

## Descripción del Proyecto

La operación remota de cargas de cómputo en satélites de órbita baja terrestre (LEO) se enfrenta a ventanas de contacto intermitentes, ancho de banda limitado, recursos embarcados restringidos y reinicios transitorios provocados por el entorno de radiación.

Este repositorio contiene el banco de pruebas reproducible, los scripts de emulación orbital y la documentación para comparar una arquitectura de orquestación *edge* autónoma (**KubeEdge**) frente a un *baseline* de Kubernetes ligero (**K3s**) en un entorno virtualizado Tierra–Satélite.

## Arquitectura del Entorno Emulado

El banco de pruebas se ejecuta sobre **KVM/QEMU + libvirt** (desarrollado en Arch Linux) con dos máquinas virtuales Ubuntu 24.04 Cloud y separación estricta entre la red de gestión y el enlace orbital:

| Nodo | Rol | Recursos | Red de Gestión (`default` NAT) | Red Orbital (`orbital-net` aislada) |
| :--- | :--- | :--- | :--- | :--- |
| **`ground-station`** | Segmento Terreno (`k3s server` / `CloudCore`, registro OCI local, receptor) | 2 vCPU, 4 GB RAM, 25 GB disco | `192.168.122.x` (SSH y métricas) | `10.10.0.10/24` (`52:54:00:00:00:10`) |
| **`leo-sat-01`** | Nodo Satélite (`k3s agent` / `EdgeCore` + SQLite, microservicio y búfer) | 2 vCPU, 2 GB RAM, 20 GB disco | `192.168.122.x` (SSH y métricas) | `10.10.0.20/24` (`52:54:00:00:00:20`) |

> **Nota sobre la red:** Todo el tráfico del clúster se vincula exclusivamente a `10.10.0.x` (`orbital-net`, puente `virbr-orb` sin salida a Internet). Esto permite inyectar latencia, pérdida de paquetes y cortes totales sin interrumpir el acceso SSH ni la recolección de métricas.

## Requisitos Previos

- **Hardware mínimo recomendado:** 16 GB de RAM y 50 GB de espacio libre en disco.
- **Software en el host:**
  ```bash
  qemu-base libvirt virt-install dnsmasq cdrtools
  sudo systemctl enable --now libvirtd
  sudo usermod -aG libvirt "$USER"
  ```
- Exportar el URI por defecto de `libvirt` para gestionar las VMs del sistema sin `-c`:
  ```bash
  export LIBVIRT_DEFAULT_URI="qemu:///system"
  ```

## Estructura del Repositorio

```text
.
├── infra/                  # Definición de red orbital-net.xml y user-data.yaml (cloud-init)
├── scripts/                # Scripts de emulación LEO (tc/NetEm + iptables) y recolección CSV
├── workload/               # Microservicio Python (v1 estable / v2 defectuosa) y manifiestos YAML
├── results/                # Datos experimentales (CSV) y scripts de gráficas
├── paper                   # Paper riguroso especificación del proyecto
└── README.md
```

## Despliegue Rápido del Banco de Pruebas

1. **Crear y activar la red orbital aislada:**
   ```bash
   sudo virsh net-start default && sudo virsh net-autostart default
   sudo virsh net-define infra/orbital-net.xml
   sudo virsh net-start orbital-net && sudo virsh net-autostart orbital-net
   ```
2. **Aprovisionar discos `qcow2` (backing file) y lanzar las VMs:**
   - Descargar `noble-server-cloudimg-amd64.img` y crear `ground-station.qcow2` (25G) y `leo-sat-01.qcow2` (20G).
   - Asegurar permisos de acceso para `libvirt-qemu` mediante `setfacl` si los discos están en `/home`.
   - Crear ambas VMs con `virt-install` y `cloud-init`.
3. **Congelar el estado limpio (`base-clean`):**
   ```bash
   virsh shutdown ground-station && virsh shutdown leo-sat-01
   virsh snapshot-create-as ground-station base-clean "Ubuntu limpio con red orbital"
   virsh snapshot-create-as leo-sat-01 base-clean "Ubuntu limpio con red orbital"
   ```
   Para alternar entre **K3s** (*baseline*) y **KubeEdge** en condiciones idénticas:
   ```bash
   virsh snapshot-revert ground-station base-clean
   virsh snapshot-revert leo-sat-01 base-clean
   ```

## Modelo Orbital y Batería de Experimentos

Se emplea un **ciclo orbital LEO escalado temporalmente** de 10 minutos: **3 minutos de ventana de contacto** (`tc/NetEm`: 40 ms ± 10 ms de latencia, 2 % de pérdida, ancho de banda de 1, 2 o 5 Mbps) seguidos de **7 minutos de desconexión total** (`iptables` bloqueando `10.10.0.10`).

Cada experimento se repite 5 veces por orquestador:

1. **Autonomía ante corte y reinicio:** Corte de 7 min con reinicio forzado del contenedor o de `leo-sat-01` en el minuto 3 (simulación de SEFI). Métricas: *downtime*, disponibilidad (%) y lotes preservados en búfer.
2. **Despliegue con ancho de banda limitado:** Actualización de la carga al inicio de una ventana de 3 min variando ancho de banda (1, 2, 5 Mbps) y tamaño de imagen (~300 MB vs. Alpine ~30 MB). Métricas: tiempo extremo a extremo y tasa de éxito.
3. **Actualización defectuosa y *rollback*:** Despliegue de `v2` (fallo a los 15 s) antes de un corte con sondas *liveness/readiness*. Métricas: tiempo de detección y recuperación tras *rollback*.
4. **Sobrecoste y resincronización:** Consumo de CPU (%) y RAM (MB) de `k3s-agent` vs. `edgecore`, y tiempo de convergencia en Tierra al restaurar el enlace.

## Autores

- **Pablo Gómez Chamorro** — (`0904pablogomez@gmail.com`)
