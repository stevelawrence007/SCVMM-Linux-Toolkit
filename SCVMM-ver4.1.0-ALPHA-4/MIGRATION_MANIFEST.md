# SCVMM Linux Template Toolkit v4
## Migration Manifest

Source:
`/home/administrator/SCVMM-Linux-Toolkit-v3`

Destination:
`/home/administrator/SCVMM-ver4`

This is an independent working copy.
The original v3 application must remain untouched until v4
has passed testing and deployment validation.

## Copied application files

- launch.sh
- manager.sh
- lib.sh
- variables.sh

## Step modules

- steps/step01_base_os.sh
- steps/step02_vmm_agent.sh
- steps/step03_specialization.sh
- steps/step04_ssh_identity.sh
- steps/step05_machine_id.sh
- steps/step06_dhcp_leases.sh
- steps/step07_network_identity.sh
- steps/step08_subscription_identity.sh
- steps/step09_fstab.sh
- steps/step10_logs_history.sh
- steps/step11_agent_logs.sh
- steps/step12_disk_reclaim.sh
- steps/step13_shutdown_readiness.sh
- steps/step14_certification.sh

## Tests

- tests/test_engine.sh

## Deliberately excluded

The following old project files were not copied:

- scvmm-linux-template-manager.sh
- scvmm-linux-template-manager.sh.step1-backup-20261118-185027
- SCVMM-Linux-Toolkit-v2.zip
- scvmmguestagent.1.0.4.1032.x64.tar
- agent/
- install
- readme.md
- README.md
- old design and instruction documents
- unrelated backups and archives

These files remain in the original v3 directory.

## External runtime state

The application uses separate state and log locations,
configured by variables.sh and lib.sh.

These are not application source files and are not copied.

## Cleanup policy

Do not delete any original v3 files until:

1. v4 passes its engine tests.
2. All 14 steps load successfully.
3. Automatic startup auditing works.
4. Step 14 certification works.
5. Interactive menu operations work.
6. A full template preparation test succeeds.

Review this manifest before removing old project files.
