# Evaluación de Orquestación Autónoma Cloud-Edge-Orbit: KubeEdge vs. K3s bajo Enlaces LEO Intermitentes

Proyecto final de la asignatura **Computación de Altas Prestaciones (CAP)** — Escuela Politécnica Superior, Universidad Autónoma de Madrid (Curso 2026/27).

## Descripción del Proyecto

La operación remota de cargas de cómputo en satélites de órbita baja terrestre (LEO) se enfrenta a ventanas de contacto intermitentes, ancho de banda limitado, recursos embarcados restringidos y reinicios transitorios provocados por el entorno de radiación (SEFI).

Este repositorio contiene el banco de pruebas reproducible, los scripts de automatización y emulación orbital, los datos experimentales y el *pipeline* de análisis para comparar una arquitectura de orquestación *edge* autónoma (**KubeEdge v1.23.1**) frente a un *baseline* de Kubernetes ligero (**K3s**) en un entorno virtualizado Tierra–Satélite.

### Objetivos Experimentales

1. **Autonomía *offline* (Exp 1):** medir la capacidad de recuperación local ante caída del contenedor (Exp 1A) y reinicio hardware/SEFI aislado sin enlace con Tierra (Exp 1B), así como la preservación de telemetría en búfer persistente.
2. **Despliegue en enlaces estrechos (Exp 2):** cuantificar el impacto del tamaño de imagen OCI (`v1-alpine` ~20 MB vs. `v1-std` ~85 MB) durante pases orbitales de 180 s a 1, 2 y 5 Mbps.
3. **Resiliencia en actualizaciones (Exp 3):** evaluar la pérdida de disponibilidad al desplegar una versión defectuosa antes de un apagón (Exp 3A) frente a ejecutar un *rollback* preventivo (Exp 3B).
4. **Sobrecoste y resincronización (Exp 4):** medir la huella de RAM (VmRSS) y CPU del agente embarcado (`k3s-agent` vs. `edgecore`) y el tiempo de reconvergencia del plano de control al recuperar señal.

## Arquitectura del Entorno Emulado

El banco de pruebas se ejecuta sobre **KVM/QEMU + libvirt** (desarrollado en Arch Linux) con dos máquinas virtuales Ubuntu 24.04 Cloud y separación estricta entre la red de gestión y el enlace orbital:

| Nodo | Rol y Servicios | Recursos | Red de Gestión (`default` NAT) | Red Orbital (`orbital-net` aislada) |
| :--- | :--- | :--- | :--- | :--- |
| **`ground-station`** | Segmento Terreno (`k3s server` / `CloudCore`, registro OCI `:5000`, receptor HTTP `:8080`, `orbital_link.sh`) | 2 vCPU, 4 GB RAM, 25 GB disco | `192.168.122.x` (SSH y control) | `10.10.0.10/24` (`52:54:00:00:00:10`) |
| **`leo-sat-01`** | Nodo Satélite (`k3s-agent` / `edgecore` + SQLite, *pod* `sat-mission`, `mosquitto` y búfer `/var/lib/sat-data`) | 2 vCPU, 2 GB RAM, 20 GB disco | `192.168.122.x` (SSH y métricas) | `10.10.0.20/24` (`52:54:00:00:00:20`) |

> **Nota sobre la red:** Todo el tráfico del clúster se vincula exclusivamente a `10.10.0.x` (`orbital-net`, puente `virbr-orb` sin salida a Internet). Esto permite inyectar latencia, pérdida de paquetes y cortes totales sin interrumpir el acceso SSH ni la recolección de métricas.

## Requisitos Previos

- **Hardware mínimo recomendado:** 16 GB de RAM y 50 GB de espacio libre en disco.
- **Software en el host:**
  - **Debian / Ubuntu (`apt`):**
    ```bash
    sudo apt update && sudo apt install -y qemu-kvm libvirt-daemon-system libvirt-clients virtinst dnsmasq-base cloud-image-utils python3-venv acl
    ```
  - **Fedora / RHEL (`dnf`):**
    ```bash
    sudo dnf install -y @virtualization virt-install dnsmasq cloud-utils-growpart genisoimage python3 acl
    ```
  - **Arch Linux (`pacman`):**
    ```bash
    sudo pacman -S --needed qemu-base libvirt virt-install dnsmasq cdrtools python acl
    ```
- **Habilitar `libvirt` y permisos de usuario:**
  ```bash
  sudo systemctl enable --now libvirtd
  sudo usermod -aG libvirt "$USER"
  ```
- Exportar el URI por defecto de `libvirt` para gestionar las VMs del sistema sin `-c` (puedes añadirlo a tu `~/.bashrc` o `~/.zshrc`):
  ```bash
  export LIBVIRT_DEFAULT_URI="qemu:///system"
  ```

## Estructura del Repositorio

```text
.
├── infra/                  # Instalación automatizada de K3s y KubeEdge, CNI, containerd y netplan
├── app/                    # Manifiestos YAML (v1-alpine, v1-std, v2-faulty) y código de carga de misión
├── experiments/            # Orquestador run_exp.sh, casos exp1–exp4, orbital_link.sh, métricas y demo
├── analysis/               # Scripts Python para estadísticas, gráficas (fig1–fig4) y tablas resumen
├── results/                # Datos experimentales brutos (3 rondas completas por orquestador)
├── orbital-net.xml         # Definición de red orbital aislada de libvirt (10.10.0.0/24)
├── user-data.yaml          # Plantilla cloud-init para aprovisionamiento inicial de las VMs
└── README.md
```

## Despliegue del Banco de Pruebas

El entorno puede desplegarse importando directamente las imágenes preconfiguradas con sus *snapshots* o construyéndolo íntegramente desde cero.

### Opción A: Inicio rápido con imágenes y *snapshots* preconfigurados

1. **Descargar las imágenes `ground-station.qcow2` y `leo-sat-01.qcow2`** desde `<ENLACE_DESCARGA_VMS>` en la raíz del repositorio y asegurar permisos de lectura/escritura para `libvirt-qemu` si residen bajo `/home`:
   ```bash
   sudo setfacl -m u:libvirt-qemu:rx "$HOME" "$HOME/Documents" "$HOME/Documents/cap" "$PWD"
   sudo setfacl -m u:libvirt-qemu:rw ground-station.qcow2 leo-sat-01.qcow2
   ```
2. **Crear y activar la red orbital aislada:**
   ```bash
   sudo virsh net-start default 2>/dev/null || true
   sudo virsh net-autostart default
   sudo virsh net-define infra/vm/orbital-net.xml
   sudo virsh net-start orbital-net && sudo virsh net-autostart orbital-net
   ```
3. **Importar ambas VMs en `libvirt`:**
   ```bash
   virt-install --name ground-station --memory 4096 --vcpus 2 \
     --disk path="$PWD/ground-station.qcow2",format=qcow2 --import \
     --os-variant ubuntu24.04 --network network=default --network network=orbital-net --noautoconsole

   virt-install --name leo-sat-01 --memory 2048 --vcpus 2 \
     --disk path="$PWD/leo-sat-01.qcow2",format=qcow2 --import \
     --os-variant ubuntu24.04 --network network=default --network network=orbital-net --noautoconsole
   ```
4. **Verificar que los *snapshots* `k3s-ready` y `kubeedge-ready` están disponibles:**
   ```bash
   virsh snapshot-list ground-station
   virsh snapshot-list leo-sat-01
   ```

### Opción B: Construcción del entorno desde cero

1. **Activar la red orbital aislada:**
   ```bash
   sudo virsh net-start default 2>/dev/null || true
   sudo virsh net-autostart default
   sudo virsh net-define infra/vm/orbital-net.xml
   sudo virsh net-start orbital-net && sudo virsh net-autostart orbital-net
   ```
2. **Descargar Ubuntu 24.04 Cloud y crear discos `qcow2` (*backing file*):**
   ```bash
   wget -O noble-server-cloudimg-amd64.img \
     [https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img](https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img)
   qemu-img create -f qcow2 -b noble-server-cloudimg-amd64.img -F qcow2 ground-station.qcow2 25G
   qemu-img create -f qcow2 -b noble-server-cloudimg-amd64.img -F qcow2 leo-sat-01.qcow2 20G
   ```
   Asegurar permisos para `libvirt-qemu` si los discos están en `/home`:
   ```bash
   sudo setfacl -m u:libvirt-qemu:rx "$HOME" "$HOME/Ruta-hasta-el-directorio" "$PWD"
   sudo setfacl -m u:libvirt-qemu:rw noble-server-cloudimg-amd64.img ground-station.qcow2 leo-sat-01.qcow2
   ```
3. **Generar semillas `cloud-init` y lanzar las VMs:**
   Editar `infra/vm/user-data.yaml` con tu clave pública SSH (`~/.ssh/id_ed25519.pub`), generar las ISOs con `cloud-localds` (asignando `10.10.0.10/24` a `ground-station` y `10.10.0.20/24` a `leo-sat-01` mediante `infra/configs/netplan-orbital-no-dns.yaml`) y lanzar ambas VMs con `virt-install`.
4. **Congelar el estado limpio (`base-clean`):**
   ```bash
   virsh shutdown ground-station && virsh shutdown leo-sat-01
   # Esperar a que ambas pasen a estado 'shut off'
   virsh snapshot-create-as ground-station base-clean "Ubuntu limpio con red orbital"
   virsh snapshot-create-as leo-sat-01 base-clean "Ubuntu limpio con red orbital"
   ```
5. **Aprovisionar K3s y congelar `k3s-ready`:**
   ```bash
   virsh snapshot-revert ground-station base-clean --running
   virsh snapshot-revert leo-sat-01 base-clean --running
   ./infra/install_k3s.sh
   virsh snapshot-create-as ground-station k3s-ready "K3s desplegado y registro OCI listo"
   virsh snapshot-create-as leo-sat-01 k3s-ready "K3s agent desplegado"
   ```
6. **Revertir a `base-clean`, aprovisionar KubeEdge v1.23.1 y congelar `kubeedge-ready`:**
   ```bash
   virsh snapshot-revert ground-station base-clean --running
   virsh snapshot-revert leo-sat-01 base-clean --running
   ./infra/install_kubeedge.sh
   virsh snapshot-create-as ground-station kubeedge-ready "K3s control-plane + CloudCore listos"
   virsh snapshot-create-as leo-sat-01 kubeedge-ready "EdgeCore + containerd + CNI listos"
   ```

## Modelo Orbital y Batería de Experimentos

Se emplea un **ciclo orbital LEO escalado temporalmente** de 10 minutos: **3 minutos de ventana de contacto** (`tc/NetEm`: 40 ms ± 10 ms de latencia, 2 % de pérdida, ancho de banda de 1, 2 o 5 Mbps) seguidos de **7 minutos (420 s) de desconexión total** (`iptables DROP` bloqueando `10.10.0.10`).

Cada experimento se repite **3 rondas** por orquestador partiendo de su respectivo *snapshot*:

1. **Autonomía ante corte y reinicio (`exp1a` / `exp1b`):** Corte de 420 s con detención forzada del contenedor (`exp1a`) o reinicio hardware de `leo-sat-01` mediante `virsh reset` (`exp1b`, simulación de SEFI) en el minuto 3. Métricas: tiempo de recuperación, ejecución *offline*, vaciado de búfer y tasa de entrega.
2. **Despliegue con ancho de banda limitado (`exp2`):** Actualización de la carga al inicio de una ventana de 180 s tras purgar la caché local (`crictl rmi --prune`), variando ancho de banda (1, 2, 5 Mbps) y tamaño de imagen (`v1-alpine` ~20 MB vs. `v1-std` ~85 MB). Métricas: tiempo extremo a extremo, bytes transferidos y tasa de éxito.
3. **Actualización defectuosa y *rollback* (`exp3a` / `exp3b`):** Despliegue de `v2-faulty` (fallo de sonda `/healthz` a los 15 s) antes de un corte de 420 s sin revertir (`exp3a`) frente a ejecutar `kubectl rollout undo` antes de perder señal (`exp3b`). Métricas: disponibilidad del servicio sano (%) y hueco máximo de interrupción.
4. **Sobrecoste y resincronización (`exp4`):** Muestreo a 1 Hz de CPU (%) y RAM (`VmRSS` en MB) de `k3s-agent` vs. `edgecore` en reposo (300 s) y durante un corte activo (420 s), más el tiempo de reconvergencia del plano de control en Tierra tras restaurar el enlace.

### Ejecución y Generación de Gráficas

```bash
# Ejecutar un experimento individual (ejemplo: 3 rondas de Exp 1B en KubeEdge)
./experiments/run_exp.sh kubeedge exp1b 3

# Ejecutar toda la batería experimental (3 rondas en K3s y KubeEdge)
./experiments/run_exp.sh k3s all 3
./experiments/run_exp.sh kubeedge all 3

# Demostración rápida en vivo (~40 s) de recuperación offline ante SEFI en KubeEdge
./experiments/demo_live.sh

# Procesar CSVs y generar figuras PDF/PNG y resumen en analysis/out/
python3 -m venv .venv
.venv/bin/pip install -r analysis/requirements.txt
./analysis/run_analysis.sh
```

## Resumen de Resultados (Media ± DT sobre 3 Rondas)

| Experimento | Métrica Principal | K3s (*Baseline*) | KubeEdge v1.23.1 |
| :--- | :--- | :---: | :---: |
| **Exp 1A** (*Container Kill*) | Recuperación *offline* / Entrega | `3,73 ± 0,31 s` / `99,6 %` | `3,16 ± 0,07 s` / `98,8 %` |
| **Exp 1B** (Reinicio SEFI) | Recuperación / Telemetría recibida | `245,51 ± 0,32 s` (online) / `45 paq.` | **`20,60 ± 0,30 s` (*offline*) / `83 paq.` (+84,4 %)** |
| **Exp 2** (`v1-alpine` ~20 MB) | Despliegue a 2 Mbps / 5 Mbps | `103,4 ± 3,3 s` / `69,7 ± 3,9 s` | `102,5 ± 1,6 s` / `70,3 ± 1,7 s` |
| **Exp 2** (`v1-std` ~85 MB) | Despliegue a 5 Mbps (pase 180 s) | `TIMEOUT` (`180,3 s`, `85,4 MB`) | `TIMEOUT` sin caché (`180,6 s`, `85,5 MB`) |
| **Exp 3A / 3B** (Actualizaciones) | Disponibilidad `v1` en corte (3A → 3B) | `5,6 %` → `99,9 %` (`7,0 s` hueco) | `6,1 %` → `99,9 %` (`7,0 s` hueco) |
| **Exp 4** (Recursos y Resync) | RAM activa / CPU activa / Resync | `191,2 MB` / `1,16 %` / **`1,98 s`** | **`88,7 MB` (-53,6 %)** / `1,43 %` / `111,39 s` |

## Autores

- **Pablo Gómez Chamorro** — (`0904pablogomez@gmail.com`)
- **Dumitru Cristian Dobrota** 
