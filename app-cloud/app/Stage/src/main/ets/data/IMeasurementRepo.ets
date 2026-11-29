/**
 * 数据访问契约 —— 北向页面唯一允许依赖的数据入口
 *
 * 归属：B（只有 B 能改）
 * 使用：C（只读、只 import，不改）
 *
 * 铁律：字段增删改，必须先改 protocol/contract.md，再改这里，再通知全队。
 */

export type SensorType = 'tilt' | 'crack' | 'vibration' | 'temp';

/** 建筑信息 —— 页面上的建筑卡片和楼层导航都从这里取 */
export interface BuildingInfo {
  id: string;         // JX-A
  name: string;       // A 座教学楼
  category: string;   // 教学楼 / 寝室楼 / 餐厅 / 图书馆
  floors: number;     // 楼层数
  area: string;       // 东区 / 南区 / 生活区
}

/** 校园建筑清单（演示数据，可按实际情况调整） */
export const BUILDINGS: BuildingInfo[] = [
  { id: 'JX-A', name: 'A 座教学楼', category: '教学楼', floors: 6, area: '东区' },
  { id: 'JX-B', name: 'B 座教学楼', category: '教学楼', floors: 5, area: '东区' },
  { id: 'SS-1', name: '1 号寝室楼', category: '寝室楼', floors: 6, area: '南区' },
  { id: 'SS-2', name: '2 号寝室楼', category: '寝室楼', floors: 6, area: '南区' },
  { id: 'CT', name: '第一餐厅', category: '餐厅', floors: 2, area: '生活区' },
  { id: 'TSG', name: '图书馆', category: '图书馆', floors: 4, area: '中心区' }
];

export function buildingName(id: string): string {
  for (let i = 0; i < BUILDINGS.length; i++) {
    if (BUILDINGS[i].id === id) {
      return BUILDINGS[i].name;
    }
  }
  return id;
}

/** 单个测点的一条数据（对应 protocol/contract.md 第三节） */
export interface Measurement {
  pointId: string;        // B03-F02-W07
  buildingId: string;     // B03
  floor: number;          // 2
  type: SensorType;
  value: number | null;   // 无效时为 null，不要用 -1 或 0 代替
  unit: string;           // deg / mm / g / ℃
  battery: number;        // Mock 电量；板端数据不提供电量字段
  source?: 'device';      // 板端数据；未设置时为 Mock 数据
  humidity?: number;      // 板端环境包湿度（%RH），挂在温度测点上展示
  online: boolean;
  ts: number;             // 毫秒时间戳，由设备提供
}

/** 查询条件，字段全部可选 = 不过滤 */
export interface MeasurementQuery {
  buildingId?: string;
  floor?: number;
  type?: SensorType;
}

export type MeasurementListener = (list: Measurement[]) => void;

/** 页面只认这个接口，不认具体实现 */
export interface IMeasurementRepo {
  query(q: MeasurementQuery): Promise<Measurement[]>;
  /** 订阅实时数据，返回 handle；组件 aboutToDisappear 时必须 unsubscribe */
  subscribe(q: MeasurementQuery, cb: MeasurementListener): number;
  unsubscribe(handle: number): void;
}

/** 三级阈值，与 docs/thresholds.md 保持一致（注意/危险/紧急） */
export function thresholdsOf(type: SensorType): number[] {
  if (type === 'tilt') {
    return [1.5, 3.0, 6.0];
  }
  if (type === 'crack') {
    return [2.0, 3.0, 6.0];
  }
  if (type === 'temp') {
    return [32.0, 38.0, 45.0];
  }
  return [0.6, 1.5, 2.5];
}

/** 0 正常 / 1 注意 / 2 危险 / 3 紧急 */
export function evaluateLevel(m: Measurement): number {
  if (!m.online || m.value === null) {
    return 0;
  }
  const t: number[] = thresholdsOf(m.type);
  const v: number = m.value;
  if (m.source === 'device' && m.type === 'vibration') {
    return 0;
  }
  if (m.source === 'device' && m.type === 'crack') {
    return v >= t[1] ? 3 : (v >= t[0] ? 2 : 0);
  }
  if (v >= t[2]) {
    return 3;
  }
  if (v >= t[1]) {
    return 2;
  }
  if (v >= t[0]) {
    return 1;
  }
  return 0;
}

/** 单位统一从这里取，不要在页面里写死字符串 */
export function unitOf(type: SensorType): string {
  if (type === 'tilt') {
    return 'deg';
  }
  if (type === 'crack') {
    return 'mm';
  }
  if (type === 'temp') {
    return '℃';
  }
  return 'g';
}

export function pointDisplayName(m: Measurement): string {
  if (m.source === 'device' && m.pointId === 'JX-A-F01-W01' && m.type === 'tilt') {
    return '倾角A（板载）';
  }
  return m.pointId;
}

/** 展示用测点编号：将内部楼栋缩写转换为用户可读名称，不修改实际 ID。 */
export function displayPointId(pointId: string): string {
  if (pointId.indexOf('JX-') === 0) {
    return `教学楼-${pointId.substring(3)}`;
  }
  if (pointId.indexOf('SS-') === 0) {
    return `寝室楼-${pointId.substring(3)}`;
  }
  if (pointId.indexOf('CT-') === 0) {
    return `食堂-${pointId.substring(3)}`;
  }
  if (pointId.indexOf('TSG-') === 0) {
    return `图书馆-${pointId.substring(4)}`;
  }
  return pointId;
}

export function displayNameOf(pointId: string, type: SensorType, source?: string): string {
  const displayId: string = displayPointId(pointId);
  if (source === 'device') {
    let name: string = '';
    if (pointId === 'JX-A-F01-W01') {
      name = '倾角A';
    } else if (pointId === 'JX-A-F01-W03') {
      name = '倾角B';
    } else if (pointId === 'JX-A-F01-W02') {
      name = '裂缝';
    } else if (pointId === 'JX-A-F01-S01') {
      name = '振动';
    } else if (pointId === 'JX-A-F01-T01') {
      name = '温度';
    }
    if (name.length > 0) {
      return displayId + '（' + name + '）';
    }
  }
  return displayId;
}
