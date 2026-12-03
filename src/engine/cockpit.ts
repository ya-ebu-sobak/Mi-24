import * as THREE from 'three';
import { MTLLoader } from 'three/addons/loaders/MTLLoader.js';
import { OBJLoader } from 'three/addons/loaders/OBJLoader.js';
import { ATGM_RAILS, PYLONS } from '../sim/weapons';
import { clamp } from '../sim/terrain';

const GEAR = 1.9;
const WHEEL_BOTTOM = -2.17;
const Y_OFFSET = -GEAR - WHEEL_BOTTOM; // +0.27
const GLASS_MTL = '2dabbeb3-a5e0-4f56-bc47-dd1bdedaf622';

// Pivots in original model space (+Z nose)
const TURRET_PIVOT = new THREE.Vector3(0.0124, 0.0, 5.4548);
const GUN_PIVOT = new THREE.Vector3(0.0124, -1.47, 5.452);
const MUZZLE_R = new THREE.Vector3(-0.0274, -1.4584, 6.6984).sub(GUN_PIVOT);
const MUZZLE_L = new THREE.Vector3(0.0535, -1.4572, 6.6987).sub(GUN_PIVOT);

const OPTIC_TURRET_PIVOT = new THREE.Vector3(-0.5431, -1.7173, 4.6452);
const OPTIC_GUN_PIVOT = new THREE.Vector3(-0.5431, -1.8011, 4.7403);
const OPTIC_EYE = new THREE.Vector3(0.0, 0.04, 0.276);

const ROTOR_MAIN_PIVOT = new THREE.Vector3(-0.186131, 1.91733, -0.733028);
const ROTOR_TAIL_PIVOT = new THREE.Vector3(0.710855, 2.124516, -11.108792);

const ROTOR_MAIN_SPIN = 45.0;
const ROTOR_TAIL_RATIO = 4.6;
const ROTOR_SPINUP = 1.6;
const ROTOR_IDLE = 0.6;
const ROTOR_BLUR_SPEED = 4.0;
const ROTOR_BLUR_FULL = 12.0;
const ROTOR_FADE = 0.97;
const FLASH_LIFE = 0.07;

const _qYaw = new THREE.Quaternion();
const _qPitch = new THREE.Quaternion();
const _qPi = new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(0, 1, 0), Math.PI);
const _xAxis = new THREE.Vector3(1, 0, 0);
const _yAxis = new THREE.Vector3(0, 1, 0);

function fixMaterials(obj: THREE.Object3D, overrideMat?: THREE.Material): void {
  obj.traverse((child) => {
    if (!(child instanceof THREE.Mesh)) return;
    child.castShadow = false;
    child.receiveShadow = true;
    if (overrideMat) {
      child.material = overrideMat;
      return;
    }
    const mats = Array.isArray(child.material) ? child.material : [child.material];
    const fixed = mats.map((m) => {
      if (!m) {
        return new THREE.MeshStandardMaterial({
          color: 0x59614d,
          roughness: 0.75,
          metalness: 0.2,
          side: THREE.DoubleSide,
        });
      }
      const std = new THREE.MeshStandardMaterial({
        name: m.name,
        side: THREE.DoubleSide,
        roughness: 0.72,
        metalness: 0.18,
      });
      const phong = m as THREE.MeshPhongMaterial;
      if (phong.map) {
        phong.map.colorSpace = THREE.SRGBColorSpace;
        std.map = phong.map;
      }
      if (phong.color) {
        std.color.copy(phong.color);
      }
      if (phong.alphaMap) {
        std.alphaMap = phong.alphaMap;
        std.alphaTest = 0.35;
      }
      if (m.name === GLASS_MTL || phong.opacity < 0.99) {
        std.transparent = true;
        std.opacity = m.name === GLASS_MTL ? 0.15 : phong.opacity;
        std.roughness = 0.06;
        std.metalness = 0.05;
        std.depthWrite = false;
        if (m.name === GLASS_MTL) {
          std.map = null;
          std.color.setRGB(0.72, 0.86, 0.95);
        }
      }
      return std;
    });
    child.material = Array.isArray(child.material) ? fixed : fixed[0];
  });
}

function loadObj(url: string, materials?: MTLLoader.MaterialCreator): Promise<THREE.Group> {
  return new Promise((resolve, reject) => {
    const loader = new OBJLoader();
    if (materials) loader.setMaterials(materials);
    loader.load(url, resolve, undefined, reject);
  });
}

function loadMtl(basePath: string, file: string): Promise<MTLLoader.MaterialCreator> {
  return new Promise((resolve, reject) => {
    const loader = new MTLLoader();
    loader.setPath(basePath);
    loader.setResourcePath(basePath);
    loader.load(
      file,
      (mtl) => {
        mtl.preload();
        resolve(mtl);
      },
      undefined,
      reject,
    );
  });
}

export class Cockpit {
  readonly root = new THREE.Group();
  private readonly cabinGroup = new THREE.Group();
  private readonly partsRoot = new THREE.Group();
  private readonly exteriorGroup = new THREE.Group();

  private turretNode: THREE.Group | null = null;
  private gunNode: THREE.Group | null = null;
  private opticNode: THREE.Group | null = null;
  private opticCamNode: THREE.Group | null = null;
  private opticPitchNode: THREE.Group | null = null;
  private opticBaseMesh: THREE.Object3D | null = null;
  private opticHeadMesh: THREE.Object3D | null = null;

  private rotorMainNode: THREE.Group | null = null;
  private rotorTailNode: THREE.Group | null = null;
  private rotorMainMats: THREE.Material[] = [];
  private rotorTailMats: THREE.Material[] = [];

  private gunFlash: Array<{ node: THREE.Group; timer: number }> = [];

  gunYaw = 0;
  gunPitch = 0;
  rotorSpeed = 0;
  rotorAngle = 0;
  exteriorVisible = true;

  constructor() {
    // cabin_*.obj already face -Z; apply Y grounding shift
    this.cabinGroup.position.set(0, Y_OFFSET, 0);
    this.root.add(this.cabinGroup);
    this.cabinGroup.add(this.exteriorGroup);

    // turret/gun/optic/rotors are in original +Z nose orientation: rotate 180° around Y + Y shift
    this.partsRoot.position.set(0, Y_OFFSET, 0);
    this.partsRoot.rotation.y = Math.PI;
    this.root.add(this.partsRoot);
  }

  async build(): Promise<boolean> {
    let mtl: MTLLoader.MaterialCreator | undefined;
    try {
      mtl = await loadMtl('/models/', 'Mi-35M.mtl');
    } catch (e) {
      console.warn('[cockpit] Failed to load Mi-35M.mtl:', e);
    }

    const interiorMat = new THREE.MeshStandardMaterial({
      color: 0x262b27,
      roughness: 0.78,
      metalness: 0.25,
      side: THREE.DoubleSide,
    });
    const glassMat = new THREE.MeshStandardMaterial({
      color: new THREE.Color(0.72, 0.86, 0.95),
      transparent: true,
      opacity: 0.15,
      roughness: 0.06,
      metalness: 0.05,
      depthWrite: false,
      side: THREE.DoubleSide,
    });
    const exteriorMat = new THREE.MeshStandardMaterial({
      color: 0x4c5443,
      roughness: 0.68,
      metalness: 0.22,
      side: THREE.DoubleSide,
    });

    const tasks: Promise<void>[] = [];

    // Interior cockpit
    tasks.push(
      loadObj('/models/cabin_0a05.obj')
        .then((obj) => {
          fixMaterials(obj, interiorMat);
          this.cabinGroup.add(obj);
        })
        .catch((e) => console.warn('[cockpit] cabin_0a05.obj load failed:', e)),
    );

    // Canopy glass
    tasks.push(
      loadObj('/models/cabin_2dab.obj')
        .then((obj) => {
          fixMaterials(obj, glassMat);
          obj.renderOrder = 5;
          this.cabinGroup.add(obj);
        })
        .catch((e) => console.warn('[cockpit] cabin_2dab.obj load failed:', e)),
    );

    // Exterior forward fuselage
    tasks.push(
      loadObj('/models/cabin_e3c4.obj')
        .then((obj) => {
          fixMaterials(obj, exteriorMat);
          this.exteriorGroup.add(obj);
        })
        .catch((e) => console.warn('[cockpit] cabin_e3c4.obj load failed:', e)),
    );

    // Procedural aft tail boom + stub wings + rocket pods + ATGM rails (connects tail rotor)
    this.buildAftAirframe(exteriorMat);

    // Turret & gun
    tasks.push(
      Promise.all([
        loadObj('/models/turret.obj', mtl),
        loadObj('/models/gun.obj', mtl),
      ])
        .then(([turretObj, gunObj]) => {
          this.turretNode = new THREE.Group();
          this.turretNode.position.copy(TURRET_PIVOT);
          this.partsRoot.add(this.turretNode);
          fixMaterials(turretObj);
          this.turretNode.add(turretObj);

          this.gunNode = new THREE.Group();
          this.gunNode.position.copy(GUN_PIVOT).sub(TURRET_PIVOT);
          this.turretNode.add(this.gunNode);
          fixMaterials(gunObj);
          this.gunNode.add(gunObj);

          this.buildMuzzleFlashes();
        })
        .catch((e) => console.warn('[cockpit] turret/gun load failed:', e)),
    );

    // Optic turret & camera head
    tasks.push(
      Promise.all([
        loadObj('/models/optic_turret.obj', mtl),
        loadObj('/models/optic_gun.obj', mtl),
      ])
        .then(([baseObj, headObj]) => {
          this.opticNode = new THREE.Group();
          this.opticNode.position.copy(OPTIC_TURRET_PIVOT);
          this.partsRoot.add(this.opticNode);
          fixMaterials(baseObj);
          this.opticNode.add(baseObj);
          this.opticBaseMesh = baseObj;

          this.opticCamNode = new THREE.Group();
          this.opticCamNode.position.copy(OPTIC_GUN_PIVOT);
          this.partsRoot.add(this.opticCamNode);
          this.opticPitchNode = new THREE.Group();
          this.opticCamNode.add(this.opticPitchNode);
          fixMaterials(headObj);
          this.opticPitchNode.add(headObj);
          this.opticHeadMesh = headObj;
        })
        .catch((e) => console.warn('[cockpit] optic load failed:', e)),
    );

    // Main & tail rotors
    tasks.push(
      Promise.all([
        loadObj('/models/rotor_main.obj', mtl),
        loadObj('/models/rotor_tail.obj', mtl),
      ])
        .then(([mainObj, tailObj]) => {
          this.rotorMainNode = new THREE.Group();
          this.rotorMainNode.position.copy(ROTOR_MAIN_PIVOT);
          this.partsRoot.add(this.rotorMainNode);
          fixMaterials(mainObj);
          this.rotorMainNode.add(mainObj);
          this.rotorMainMats = this.collectMaterials(mainObj);

          this.rotorTailNode = new THREE.Group();
          this.rotorTailNode.position.copy(ROTOR_TAIL_PIVOT);
          this.partsRoot.add(this.rotorTailNode);
          fixMaterials(tailObj);
          this.rotorTailNode.add(tailObj);
          this.rotorTailMats = this.collectMaterials(tailObj);
        })
        .catch((e) => console.warn('[cockpit] rotors load failed:', e)),
    );

    await Promise.all(tasks);
    this.setGunPose(this.gunYaw, this.gunPitch);
    return true;
  }

  private buildAftAirframe(mat: THREE.Material): void {
    const darkMat = new THREE.MeshStandardMaterial({
      color: 0x2b2e28,
      roughness: 0.7,
      metalness: 0.35,
    });
    // Tail boom extending from z=+3.8 back to tail rotor at z=+11.11
    const boomGeo = new THREE.CylinderGeometry(0.32, 0.58, 7.5, 10);
    boomGeo.rotateX(Math.PI / 2);
    const boom = new THREE.Mesh(boomGeo, mat);
    boom.position.set(0, 0.3, 7.4);
    this.exteriorGroup.add(boom);

    // Vertical tail fin
    const finGeo = new THREE.BoxGeometry(0.18, 2.2, 1.3);
    const fin = new THREE.Mesh(finGeo, mat);
    fin.position.set(0, 1.3, 10.9);
    fin.rotation.x = -0.35;
    this.exteriorGroup.add(fin);

    // Horizontal stabilizers
    const stabGeo = new THREE.BoxGeometry(3.2, 0.08, 0.7);
    const stab = new THREE.Mesh(stabGeo, mat);
    stab.position.set(0, 0.35, 9.6);
    this.exteriorGroup.add(stab);

    // Stub wings + S-8 rocket pods + ATGM rails (placed in body space, so subtract Y_OFFSET inside cabinGroup)
    const wingGeo = new THREE.BoxGeometry(6.8, 0.14, 1.35);
    const wing = new THREE.Mesh(wingGeo, mat);
    wing.position.set(0, 0.0 - Y_OFFSET, -1.0);
    wing.rotation.z = 0.0;
    this.exteriorGroup.add(wing);

    const podGeo = new THREE.CylinderGeometry(0.24, 0.24, 1.9, 10);
    podGeo.rotateX(Math.PI / 2);
    for (const p of PYLONS) {
      const pod = new THREE.Mesh(podGeo, darkMat);
      pod.position.set(p.x, p.y - Y_OFFSET, p.z);
      this.exteriorGroup.add(pod);
    }

    const railGeo = new THREE.BoxGeometry(0.22, 0.14, 1.7);
    for (const r of ATGM_RAILS) {
      const rail = new THREE.Mesh(railGeo, darkMat);
      rail.position.set(r.x, r.y - Y_OFFSET, r.z);
      this.exteriorGroup.add(rail);
    }
  }

  private buildMuzzleFlashes(): void {
    if (!this.gunNode) return;
    const flashGeo = new THREE.SphereGeometry(0.09, 8, 5);
    const flashMat = new THREE.MeshBasicMaterial({
      color: new THREE.Color(1.0, 0.82, 0.45),
      transparent: true,
      opacity: 0.95,
    });
    for (const m of [MUZZLE_R, MUZZLE_L]) {
      const holder = new THREE.Group();
      holder.position.copy(m);
      holder.visible = false;

      const sphere = new THREE.Mesh(flashGeo, flashMat);
      holder.add(sphere);

      const omni = new THREE.PointLight(0xffc76b, 2.5, 1.3, 1.5);
      holder.add(omni);

      const spot = new THREE.SpotLight(0xffc76b, 3.0, 7.0, Math.PI / 3, 0.4, 1.2);
      spot.target.position.set(0, 0, 4.0);
      holder.add(spot);
      holder.add(spot.target);

      this.gunNode.add(holder);
      this.gunFlash.push({ node: holder, timer: 0 });
    }
  }

  private collectMaterials(obj: THREE.Object3D): THREE.Material[] {
    const out: THREE.Material[] = [];
    obj.traverse((child) => {
      if (child instanceof THREE.Mesh) {
        const mats = Array.isArray(child.material) ? child.material : [child.material];
        for (const m of mats) {
          if (m && !out.includes(m)) out.push(m);
        }
      }
    });
    return out;
  }

  setExteriorVisible(v: boolean): void {
    this.exteriorVisible = v;
    this.exteriorGroup.visible = v;
  }

  setOpticVisible(v: boolean): void {
    if (this.opticBaseMesh) this.opticBaseMesh.visible = v;
    if (this.opticHeadMesh) this.opticHeadMesh.visible = v;
  }

  setGunPose(yaw: number, pitch: number): void {
    this.gunYaw = yaw;
    this.gunPitch = pitch;
    if (this.turretNode && this.gunNode) {
      this.turretNode.rotation.y = yaw;
      this.gunNode.rotation.x = -pitch;
    }
    if (this.opticNode && this.opticCamNode && this.opticPitchNode) {
      this.opticNode.rotation.y = yaw;
      this.opticCamNode.rotation.y = yaw;
      this.opticPitchNode.rotation.x = -pitch;
    }
  }

  update(col: number, crashed: boolean, dt: number): void {
    // Update muzzle flash timers
    for (const f of this.gunFlash) {
      if (f.timer > 0) {
        f.timer -= dt;
        if (f.timer <= 0) f.node.visible = false;
      }
    }

    if (!this.rotorMainNode || !this.rotorTailNode) return;
    const target = crashed
      ? 0.0
      : ROTOR_IDLE + (ROTOR_MAIN_SPIN - ROTOR_IDLE) * clamp(col, 0.0, 1.0);
    this.rotorSpeed = THREE.MathUtils.lerp(
      this.rotorSpeed,
      target,
      Math.min(1.0, ROTOR_SPINUP * dt),
    );
    this.rotorAngle = (this.rotorAngle + this.rotorSpeed * dt) % (Math.PI * 2);
    this.rotorMainNode.rotation.y = this.rotorAngle;
    this.rotorTailNode.rotation.x = this.rotorAngle * ROTOR_TAIL_RATIO;

    const b = clamp(
      (this.rotorSpeed - ROTOR_BLUR_SPEED) / (ROTOR_BLUR_FULL - ROTOR_BLUR_SPEED),
      0.0,
      1.0,
    );
    const opacity = 1.0 - b * ROTOR_FADE;
    for (const m of this.rotorMainMats) {
      m.transparent = b > 0.01;
      m.opacity = opacity;
    }
    for (const m of this.rotorTailMats) {
      m.transparent = b > 0.01;
      m.opacity = opacity;
    }
  }

  flashMuzzle(right: boolean): void {
    const f = this.gunFlash[right ? 0 : 1];
    if (!f) return;
    f.node.visible = true;
    f.timer = FLASH_LIFE;
  }

  gunMuzzleBody(right: boolean): THREE.Vector3 {
    const m = (right ? MUZZLE_R : MUZZLE_L).clone();
    _qPitch.setFromAxisAngle(_xAxis, -this.gunPitch);
    m.applyQuaternion(_qPitch);
    m.add(GUN_PIVOT).sub(TURRET_PIVOT);
    _qYaw.setFromAxisAngle(_yAxis, this.gunYaw);
    m.applyQuaternion(_qYaw);
    m.add(TURRET_PIVOT).applyQuaternion(_qPi);
    m.y += Y_OFFSET;
    return m;
  }

  opticCamBody(): THREE.Vector3 {
    const m = OPTIC_EYE.clone();
    _qPitch.setFromAxisAngle(_xAxis, -this.gunPitch);
    _qYaw.setFromAxisAngle(_yAxis, this.gunYaw);
    m.applyQuaternion(_qPitch).applyQuaternion(_qYaw);
    m.add(OPTIC_GUN_PIVOT).applyQuaternion(_qPi);
    m.y += Y_OFFSET;
    return m;
  }
}
