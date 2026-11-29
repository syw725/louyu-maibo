/**
 * 数据源工厂 —— 全 App 唯一决定"用假数据还是真设备"的地方
 *
 * 板子到了以后，只改这一个文件，页面一行不动。
 * 归属：B
 */

import { IMeasurementRepo } from './IMeasurementRepo';
import { MockRepo } from './MockRepo';
import { DeviceRepo } from './DeviceRepo';
import { CloudRepo } from './CloudRepo';

export const USE_DEVICE: boolean = true;
export const USE_CLOUD: boolean = true;

export class RepoFactory {
  private static instance: IMeasurementRepo | null = null;

  static get(): IMeasurementRepo {
    if (RepoFactory.instance === null)
    {
      if (USE_CLOUD)
      {
        RepoFactory.instance = new CloudRepo();
      }
      else
      {
        RepoFactory.instance = USE_DEVICE ? new DeviceRepo() : new MockRepo();
      }
    }
    return RepoFactory.instance;
  }
}
