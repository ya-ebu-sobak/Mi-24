import * as THREE from 'three';
import { RoomEnvironment } from 'three/addons/environments/RoomEnvironment.js';
import { SeededRng } from '../sim/rng';
import { clamp, heightAt } from '../sim/terrain';

export interface WorldHandles {
  root: THREE.Group;
  sun: THREE.DirectionalLight;
  dispose: () => void;
}

export function buildWorld(
  scene: THREE.Scene,
  renderer: THREE.WebGLRenderer,
  worldSeed: number,
  isSoftwareGl: boolean,
): WorldHandles {
  const root = new THREE.Group();
  const rng = new SeededRng(worldSeed);

  // Studio IBL environment for metallic & glass PBR reflections
  const pmrem = new THREE.PMREMGenerator(renderer);
  const envTex = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
  scene.environment = envTex;
  pmrem.dispose();

  // Horizon-matched sky and exponential fog
  const skyColor = new THREE.Color(0xa9bfcc);
  scene.background = skyColor;
  scene.fog = new THREE.FogExp2(0xa9bfcc, 0.00038);

  // Procedural sky dome gradient
  const skyCanvas = document.createElement('canvas');
  skyCanvas.width = 4;
  skyCanvas.height = 256;
  const sctx = skyCanvas.getContext('2d')!;
  const grad = sctx.createLinearGradient(0, 0, 0, 256);
  grad.addColorStop(0.0, '#3e6fa3');
  grad.addColorStop(0.42, '#7ba4c9');
  grad.addColorStop(0.5, '#a9bfcc');
  grad.addColorStop(0.58, '#8fa3a8');
  grad.addColorStop(1.0, '#5a6354');
  sctx.fillStyle = grad;
  sctx.fillRect(0, 0, 4, 256);
  const skyTex = new THREE.CanvasTexture(skyCanvas);
  skyTex.colorSpace = THREE.SRGBColorSpace;
  const skyGeo = new THREE.SphereGeometry(7500, 24, 16);
  const skyMat = new THREE.MeshBasicMaterial({
    map: skyTex,
    side: THREE.BackSide,
    depthWrite: false,
    fog: false,
  });
  const skyDome = new THREE.Mesh(skyGeo, skyMat);
  root.add(skyDome);

  // Warm/cool outdoor lighting rig
  const hemi = new THREE.HemisphereLight(0xb8d7f0, 0x5c533c, 0.85);
  root.add(hemi);

  const sun = new THREE.DirectionalLight(0xfff1d6, 2.0);
  sun.position.set(160, 240, 120);
  sun.castShadow = !isSoftwareGl;
  sun.shadow.mapSize.set(2048, 2048);
  sun.shadow.camera.near = 10;
  sun.shadow.camera.far = 700;
  const d = 140;
  sun.shadow.camera.left = -d;
  sun.shadow.camera.right = d;
  sun.shadow.camera.top = d;
  sun.shadow.camera.bottom = -d;
  sun.shadow.bias = -0.0005;
  sun.shadow.normalBias = 0.02;
  root.add(sun);
  root.add(sun.target);

  // Terrain mesh (160x160 grid over 8000x8000m)
  const n = 160;
  const size = 8000.0;
  const step = size / n;
  const hs = new Float32Array((n + 1) * (n + 1));
  for (let i = 0; i <= n; i++) {
    for (let j = 0; j <= n; j++) {
      hs[i * (n + 1) + j] = heightAt(-size / 2 + i * step, -size / 2 + j * step);
    }
  }

  const triCount = n * n * 2;
  const positions = new Float32Array(triCount * 3 * 3);
  const colors = new Float32Array(triCount * 3 * 3);
  const cLow = new THREE.Color(0x61753f);
  const cHigh = new THREE.Color(0x8a7a58);
  const cTmp = new THREE.Color();

  let ptr = 0;
  const pushTri = (
    ax: number,
    ay: number,
    az: number,
    bx: number,
    by: number,
    bz: number,
    cx: number,
    cy: number,
    cz: number,
  ) => {
    const avgH = (ay + by + cy) / 3.0;
    cTmp.copy(cLow).lerp(cHigh, clamp(avgH / 28.0, 0.0, 1.0));
    const k = rng.range(0.93, 1.07);
    const r = cTmp.r * k;
    const g = cTmp.g * k;
    const b = cTmp.b * k;

    positions[ptr] = ax;
    positions[ptr + 1] = ay;
    positions[ptr + 2] = az;
    colors[ptr] = r;
    colors[ptr + 1] = g;
    colors[ptr + 2] = b;

    positions[ptr + 3] = bx;
    positions[ptr + 4] = by;
    positions[ptr + 5] = bz;
    colors[ptr + 3] = r;
    colors[ptr + 4] = g;
    colors[ptr + 5] = b;

    positions[ptr + 6] = cx;
    positions[ptr + 7] = cy;
    positions[ptr + 8] = cz;
    colors[ptr + 6] = r;
    colors[ptr + 7] = g;
    colors[ptr + 8] = b;

    ptr += 9;
  };

  for (let i = 0; i < n; i++) {
    for (let j = 0; j < n; j++) {
      const x0 = -size / 2 + i * step;
      const z0 = -size / 2 + j * step;
      const yA = hs[i * (n + 1) + j];
      const yB = hs[(i + 1) * (n + 1) + j];
      const yC = hs[i * (n + 1) + j + 1];
      const yD = hs[(i + 1) * (n + 1) + j + 1];
      // CCW winding when viewed from +Y
      pushTri(x0, yA, z0, x0, yC, z0 + step, x0 + step, yB, z0);
      pushTri(x0 + step, yB, z0, x0, yC, z0 + step, x0 + step, yD, z0 + step);
    }
  }

  const terrGeo = new THREE.BufferGeometry();
  terrGeo.setAttribute('position', new THREE.BufferAttribute(positions, 3));
  terrGeo.setAttribute('color', new THREE.BufferAttribute(colors, 3));
  terrGeo.computeVertexNormals();
  const terrMat = new THREE.MeshStandardMaterial({
    vertexColors: true,
    roughness: 0.96,
    metalness: 0.0,
    side: THREE.DoubleSide,
  });
  const terrMesh = new THREE.Mesh(terrGeo, terrMat);
  terrMesh.receiveShadow = true;
  root.add(terrMesh);

  // Helipad
  const padGeo = new THREE.CylinderGeometry(14.0, 14.0, 0.3, 32);
  const padMat = new THREE.MeshStandardMaterial({
    color: 0x4a4a48,
    roughness: 0.9,
    metalness: 0.05,
  });
  const padMesh = new THREE.Mesh(padGeo, padMat);
  padMesh.position.set(0, 0.15, 0);
  padMesh.receiveShadow = true;
  root.add(padMesh);

  const ringGeo = new THREE.RingGeometry(9.2, 10.2, 48);
  ringGeo.rotateX(-Math.PI / 2);
  const ringMat = new THREE.MeshBasicMaterial({
    color: 0xefefef,
    polygonOffset: true,
    polygonOffsetFactor: -1,
    polygonOffsetUnits: -1,
  });
  const ringMesh = new THREE.Mesh(ringGeo, ringMat);
  ringMesh.position.set(0, 0.31, 0);
  root.add(ringMesh);

  // H marking on pad
  const hMat = new THREE.MeshBasicMaterial({
    color: 0xe8b931,
    polygonOffset: true,
    polygonOffsetFactor: -2,
    polygonOffsetUnits: -2,
  });
  const hBarGeo = new THREE.PlaneGeometry(1.0, 7.0);
  hBarGeo.rotateX(-Math.PI / 2);
  const hCrossGeo = new THREE.PlaneGeometry(4.4, 1.0);
  hCrossGeo.rotateX(-Math.PI / 2);
  const hLeft = new THREE.Mesh(hBarGeo, hMat);
  hLeft.position.set(-2.2, 0.315, 0);
  const hRight = new THREE.Mesh(hBarGeo, hMat);
  hRight.position.set(2.2, 0.315, 0);
  const hCross = new THREE.Mesh(hCrossGeo, hMat);
  hCross.position.set(0, 0.315, 0);
  root.add(hLeft, hRight, hCross);

  // Trees (900 instanced cones)
  const treeCount = 900;
  const coneGeo = new THREE.ConeGeometry(2.2, 9.0, 5);
  const treeMat = new THREE.MeshStandardMaterial({
    color: 0xffffff,
    roughness: 0.92,
    metalness: 0.0,
  });
  const trees = new THREE.InstancedMesh(coneGeo, treeMat, treeCount);
  trees.castShadow = !isSoftwareGl;
  trees.receiveShadow = true;
  const dummy = new THREE.Object3D();
  const baseTreeCol = new THREE.Color(0x2f4a2a);
  for (let i = 0; i < treeCount; i++) {
    let x = rng.range(-2800, 2800);
    let z = rng.range(-2800, 2800);
    while (Math.hypot(x, z) < 90.0) {
      x = rng.range(-2800, 2800);
      z = rng.range(-2800, 2800);
    }
    const s = rng.range(0.7, 1.7);
    dummy.position.set(x, heightAt(x, z) + 4.5 * s, z);
    dummy.rotation.set(0, rng.range(0, Math.PI * 2), 0);
    dummy.scale.set(s, s, s);
    dummy.updateMatrix();
    trees.setMatrixAt(i, dummy.matrix);
    cTmp.copy(baseTreeCol).multiplyScalar(rng.range(0.85, 1.15));
    trees.setColorAt(i, cTmp);
  }
  trees.instanceMatrix.needsUpdate = true;
  if (trees.instanceColor) trees.instanceColor.needsUpdate = true;
  trees.computeBoundingSphere();
  root.add(trees);

  // Buildings (70 instanced boxes)
  const bldgCount = 70;
  const boxGeo = new THREE.BoxGeometry(1, 1, 1);
  const bldgMat = new THREE.MeshStandardMaterial({
    color: 0xffffff,
    roughness: 0.88,
    metalness: 0.05,
  });
  const bldgs = new THREE.InstancedMesh(boxGeo, bldgMat, bldgCount);
  bldgs.castShadow = !isSoftwareGl;
  bldgs.receiveShadow = true;
  for (let i = 0; i < bldgCount; i++) {
    let x = rng.range(-1800, 1800);
    let z = rng.range(-1800, 1800);
    while (Math.hypot(x, z) < 120.0) {
      x = rng.range(-1800, 1800);
      z = rng.range(-1800, 1800);
    }
    const sx = rng.range(8, 26);
    const sy = rng.range(5, 16);
    const sz = rng.range(8, 26);
    dummy.position.set(x, heightAt(x, z) + sy * 0.5 - 1.0, z);
    dummy.rotation.set(0, rng.range(0, Math.PI * 2), 0);
    dummy.scale.set(sx, sy, sz);
    dummy.updateMatrix();
    bldgs.setMatrixAt(i, dummy.matrix);
    cTmp.setHSL(rng.range(0.08, 0.14), 0.12, rng.range(0.5, 0.75));
    bldgs.setColorAt(i, cTmp);
  }
  bldgs.instanceMatrix.needsUpdate = true;
  if (bldgs.instanceColor) bldgs.instanceColor.needsUpdate = true;
  bldgs.computeBoundingSphere();
  root.add(bldgs);

  scene.add(root);

  return {
    root,
    sun,
    dispose: () => {
      scene.remove(root);
      skyGeo.dispose();
      skyMat.dispose();
      skyTex.dispose();
      terrGeo.dispose();
      terrMat.dispose();
      padGeo.dispose();
      padMat.dispose();
      ringGeo.dispose();
      ringMat.dispose();
      hBarGeo.dispose();
      hCrossGeo.dispose();
      hMat.dispose();
      coneGeo.dispose();
      treeMat.dispose();
      boxGeo.dispose();
      bldgMat.dispose();
      envTex.dispose();
    },
  };
}
