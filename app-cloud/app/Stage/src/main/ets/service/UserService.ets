/**
 * 用户与角色服务 —— 双账号登录（值班/巡检一线 + 主管）
 *
 * 文档"角色定义"与 Tab3 板块A、F 的账号体系；页面通过 isSupervisor() 控制功能显隐。
 * 归属：B
 */

import { preferences, relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { util } from '@kit.ArkTS';

const STORE_FILE: string = 'campus_health_store';
const STORE_KEY: string = 'users_v1';
const SESSION_KEY: string = 'session_user';
const DATABASE_NAME: string = 'campus_health_users.db';
const DOMAIN: number = 0x0000;
const BACKUP_FORMAT: string = 'campus-health-accounts';
const BACKUP_VERSION: number = 1;
const BACKUP_ITERATIONS: number = 150000;

interface AccountBackup {
  id: string;
  name: string;
  role: Role;
  dept: string;
  phone: string;
  password: string;
}

interface EncryptedBackup {
  format: string;
  version: number;
  iterations: number;
  salt: string;
  iv: string;
  ciphertext: string;
}

interface BackupPayload {
  format: string;
  version: number;
  accounts: AccountBackup[];
}

export type Role = 'staff' | 'supervisor';

export interface Account {
  id: string;
  name: string;
  role: Role;
  dept: string;
  phone: string;
  password: string;
}

export type UserListener = () => void;

class UserService {
  private legacyStore: preferences.Preferences | null = null;
  private db: relationalStore.RdbStore | null = null;
  private ready: boolean = false;
  private writeQueue: Promise<void> = Promise.resolve();
  private accounts: Account[] = UserService.seedAccounts();
  private currentId: string = '';
  private listeners: Map<number, UserListener> = new Map<number, UserListener>();
  private handleSeq: number = 0;

  private static seedAccounts(): Account[] {
    return [
      {
        id: 'U1', name: '陈晨', role: 'staff', dept: '运维值班组',
        phone: '13800001123', password: '123456'
      },
      {
        id: 'U2', name: '王峰', role: 'staff', dept: '巡检班',
        phone: '13800002245', password: '123456'
      },
      {
        id: 'U3', name: '李工', role: 'supervisor', dept: '运维部',
        phone: '13800003367', password: '123456'
      }
    ];
  }

  init(ctx: common.Context): void {
    this.initialize(ctx).catch((err: Error) => {
      hilog.error(DOMAIN, 'UserService', 'Failed to initialize user database: %{public}s', err.message);
    });
  }

  private async initialize(ctx: common.Context): Promise<void> {
    const config: relationalStore.StoreConfig = {
      name: DATABASE_NAME,
      securityLevel: relationalStore.SecurityLevel.S1
    };
    const db: relationalStore.RdbStore = await relationalStore.getRdbStore(ctx, config);
    this.db = db;
    await db.executeSql(
      'CREATE TABLE IF NOT EXISTS accounts (id TEXT PRIMARY KEY, name TEXT NOT NULL, role TEXT NOT NULL, dept TEXT NOT NULL, phone TEXT NOT NULL, password TEXT NOT NULL)'
    );
    await db.executeSql(
      'CREATE TABLE IF NOT EXISTS user_session (key TEXT PRIMARY KEY, value TEXT NOT NULL)'
    );

    this.legacyStore = preferences.getPreferencesSync(ctx, { name: STORE_FILE });
    const accountResult = await db.querySql(
      'SELECT id, name, role, dept, phone, password FROM accounts ORDER BY rowid'
    );
    const storedAccounts: Account[] = [];
    try {
      while (accountResult.goToNextRow()) {
        storedAccounts.push({
          id: accountResult.getString(0),
          name: accountResult.getString(1),
          role: accountResult.getString(2) as Role,
          dept: accountResult.getString(3),
          phone: accountResult.getString(4),
          password: accountResult.getString(5)
        });
      }
    } finally {
      accountResult.close();
    }

    if (storedAccounts.length > 0) {
      this.accounts = storedAccounts;
    } else {
      const oldAccounts: string = this.legacyStore.getSync(STORE_KEY, '') as string;
      this.accounts = oldAccounts.length > 0
        ? JSON.parse(oldAccounts) as Account[]
        : UserService.seedAccounts();
      await this.writeAccounts();
    }

    const sessionResult = await db.querySql(
      'SELECT value FROM user_session WHERE key = ?',
      ['current_user']
    );
    let storedSession: string = '';
    try {
      if (sessionResult.goToNextRow()) {
        storedSession = sessionResult.getString(0);
      }
    } finally {
      sessionResult.close();
    }
    this.currentId = storedSession.length > 0
      ? storedSession
      : (this.legacyStore.getSync(SESSION_KEY, '') as string);
    if (this.byId(this.currentId) === undefined) {
      this.currentId = '';
    }
    this.ready = true;
    await this.persist();
    this.emit();
  }

  private async writeAccounts(): Promise<void> {
    if (this.db === null) {
      return;
    }
    for (let i = 0; i < this.accounts.length; i++) {
      const account: Account = this.accounts[i];
      await this.db.executeSql(
        'INSERT OR REPLACE INTO accounts (id, name, role, dept, phone, password) VALUES (?, ?, ?, ?, ?, ?)',
        [account.id, account.name, account.role, account.dept, account.phone, account.password]
      );
    }
  }

  private persist(): Promise<void> {
    if (this.db === null || !this.ready) {
      return Promise.resolve();
    }
    this.writeQueue = this.writeQueue.then(async () => {
      await this.writeAccounts();
      if (this.db !== null) {
        await this.db.executeSql(
          'INSERT OR REPLACE INTO user_session (key, value) VALUES (?, ?)',
          ['current_user', this.currentId]
        );
      }
    }).catch((err: Error) => {
      hilog.error(DOMAIN, 'UserService', 'Failed to persist user data: %{public}s', err.message);
    });
    return this.writeQueue;
  }

  list(): Account[] {
    return this.accounts.slice();
  }

  isReady(): boolean {
    return this.ready;
  }

  byId(id: string): Account | undefined {
    for (let i = 0; i < this.accounts.length; i++) {
      if (this.accounts[i].id === id) {
        return this.accounts[i];
      }
    }
    return undefined;
  }

  /** 登录：账号或姓名 + 密码 */
  login(nameOrId: string, password: string): Account | undefined {
    if (!this.ready) {
      return undefined;
    }
    for (let i = 0; i < this.accounts.length; i++) {
      const a: Account = this.accounts[i];
      if ((a.id === nameOrId || a.name === nameOrId) && a.password === password) {
        this.currentId = a.id;
        this.persist();
        this.emit();
        return a;
      }
    }
    return undefined;
  }

  async register(accountName: string, displayName: string, password: string, role: Role): Promise<void> {
    if (!this.ready || this.db === null) {
      throw new Error('本地用户数据库正在初始化，请稍后重试');
    }
    const loginName: string = accountName.trim();
    const realName: string = displayName.trim();
    if (loginName.length === 0 || realName.length === 0 || password.length === 0) {
      throw new Error('账号、姓名和密码不能为空');
    }
    if (this.accounts.some((account: Account) => account.name === loginName || account.id === loginName)) {
      throw new Error('该账号已存在，请更换账号');
    }
    const account: Account = {
      id: loginName,
      name: realName,
      role: role,
      dept: role === 'supervisor' ? '运维部' : '未分配',
      phone: '',
      password: password
    };

    await this.writeQueue;
    const db: relationalStore.RdbStore = this.db;
    db.beginTransaction();
    try {
      await db.executeSql(
        'INSERT INTO accounts (id, name, role, dept, phone, password) VALUES (?, ?, ?, ?, ?, ?)',
        [account.id, account.name, account.role, account.dept, account.phone, account.password]
      );
      db.commit();
    } catch (_) {
      db.rollBack();
      throw new Error('账号保存失败，请稍后重试');
    }
    this.accounts.push(account);
    this.emit();
  }

  logout(): void {
    this.currentId = '';
    this.persist();
    this.emit();
  }

  /** 当前登录用户；未登录返回 undefined */
  me(): Account | undefined {
    return this.currentId === '' ? undefined : this.byId(this.currentId);
  }

  isLoggedIn(): boolean {
    return this.currentId !== '';
  }

  isSupervisor(): boolean {
    const a: Account | undefined = this.me();
    return a !== undefined && a.role === 'supervisor';
  }

  /** 角色权限说明（个人信息卡展示） */
  roleDesc(): string {
    if (this.isSupervisor()) {
      return '一线全部权限 + 审核归档、优先级调整、阈值配置、人员与审计管理';
    }
    return '观测告警、认领工单、现场处置、巡检打卡；无配置与审批权限';
  }

  setRole(id: string, role: Role, actor: string): void {
    for (let i = 0; i < this.accounts.length; i++) {
      if (this.accounts[i].id === id) {
        this.accounts[i].role = role;
        this.persist();
        this.emit();
        break;
      }
    }
  }

  subscribe(cb: UserListener): number {
    this.handleSeq++;
    this.listeners.set(this.handleSeq, cb);
    return this.handleSeq;
  }

  unsubscribe(handle: number): void {
    this.listeners.delete(handle);
  }

  private emit(): void {
    const keys: number[] = Array.from(this.listeners.keys());
    for (let i = 0; i < keys.length; i++) {
      const cb: UserListener | undefined = this.listeners.get(keys[i]);
      if (cb !== undefined) {
        cb();
      }
    }
  }

  private bytesToHex(data: Uint8Array): string {
    let result: string = '';
    for (let i = 0; i < data.length; i++) {
      result += data[i].toString(16).padStart(2, '0');
    }
    return result;
  }

  private hexToBytes(value: string): Uint8Array {
    if (value.length % 2 !== 0 || !/^[0-9a-f]*$/i.test(value)) {
      throw new Error('账号备份文件格式无效');
    }
    const data: Uint8Array = new Uint8Array(value.length / 2);
    for (let i = 0; i < data.length; i++) {
      data[i] = parseInt(value.substring(i * 2, i * 2 + 2), 16);
    }
    return data;
  }

  private async deriveBackupKey(password: string, salt: Uint8Array): Promise<cryptoFramework.SymKey> {
    const kdf: cryptoFramework.Kdf = cryptoFramework.createKdf('PBKDF2|SHA256');
    const spec: cryptoFramework.PBKDF2Spec = {
      algName: 'PBKDF2',
      password: password,
      salt: salt,
      iterations: BACKUP_ITERATIONS,
      keySize: 32
    };
    const keyData: cryptoFramework.DataBlob = await kdf.generateSecret(spec);
    return cryptoFramework.createSymKeyGenerator('AES256').convertKeySync(keyData);
  }

  async exportEncryptedBackup(password: string): Promise<string> {
    if (!this.isSupervisor()) {
      throw new Error('仅主管可以导出账号备份');
    }
    if (password.length < 8) {
      throw new Error('备份口令至少需要 8 位');
    }
    const encoder: util.TextEncoder = new util.TextEncoder();
    const plaintext: Uint8Array = encoder.encode(JSON.stringify({
      format: BACKUP_FORMAT,
      version: BACKUP_VERSION,
      accounts: this.accounts
    }));
    const random: cryptoFramework.Random = cryptoFramework.createRandom();
    const salt: Uint8Array = (await random.generateRandom(16)).data;
    const iv: Uint8Array = (await random.generateRandom(12)).data;
    const key: cryptoFramework.SymKey = await this.deriveBackupKey(password, salt);
    const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
    const params: cryptoFramework.GcmParamsSpec = {
      algName: 'GCM',
      iv: { data: iv },
      aad: { data: encoder.encode(`${BACKUP_FORMAT}:${BACKUP_VERSION}`) },
      authTag: { data: new Uint8Array(16) }
    };
    await cipher.init(cryptoFramework.CryptoMode.ENCRYPT_MODE, key, params);
    const encrypted: cryptoFramework.DataBlob = await cipher.doFinal({ data: plaintext });
    const backup: EncryptedBackup = {
      format: BACKUP_FORMAT,
      version: BACKUP_VERSION,
      iterations: BACKUP_ITERATIONS,
      salt: this.bytesToHex(salt),
      iv: this.bytesToHex(iv),
      ciphertext: this.bytesToHex(encrypted.data)
    };
    return JSON.stringify(backup);
  }

  private validateBackupAccounts(payload: BackupPayload): Account[] {
    if (payload === null || payload.format !== BACKUP_FORMAT || payload.version !== BACKUP_VERSION ||
      !Array.isArray(payload.accounts) || payload.accounts.length === 0 || payload.accounts.length > 500) {
      throw new Error('账号备份版本或内容不受支持');
    }
    const ids: Set<string> = new Set<string>();
    const imported: Account[] = [];
    for (let i = 0; i < payload.accounts.length; i++) {
      const account: AccountBackup = payload.accounts[i];
      if (account === null || typeof account.id !== 'string' || account.id.trim().length === 0 ||
        typeof account.name !== 'string' || account.name.trim().length === 0 ||
        (account.role !== 'staff' && account.role !== 'supervisor') ||
        typeof account.dept !== 'string' || typeof account.phone !== 'string' ||
        typeof account.password !== 'string' || account.password.length === 0 ||
        ids.has(account.id)) {
        throw new Error('备份含有缺失或重复的账号信息');
      }
      ids.add(account.id);
      imported.push({
        id: account.id,
        name: account.name,
        role: account.role,
        dept: account.dept,
        phone: account.phone,
        password: account.password
      });
    }
    if (!imported.some((account: Account) => account.role === 'supervisor')) {
      throw new Error('备份中没有主管账号，无法导入');
    }
    return imported;
  }

  async importEncryptedBackup(serialized: string, password: string): Promise<number> {
    if (!this.isSupervisor()) {
      throw new Error('仅主管可以导入账号备份');
    }
    if (password.length === 0 || this.db === null || !this.ready) {
      throw new Error('数据库尚未就绪或备份口令为空');
    }
    if (serialized.length > 5 * 1024 * 1024) {
      throw new Error('账号备份文件过大');
    }
    let backup: EncryptedBackup;
    try {
      backup = JSON.parse(serialized) as EncryptedBackup;
    } catch (_) {
      throw new Error('无法读取账号备份文件');
    }
    if (backup === null || backup.format !== BACKUP_FORMAT || backup.version !== BACKUP_VERSION ||
      backup.iterations !== BACKUP_ITERATIONS || typeof backup.salt !== 'string' ||
      typeof backup.iv !== 'string' || typeof backup.ciphertext !== 'string') {
      throw new Error('账号备份版本或格式不受支持');
    }
    const salt: Uint8Array = this.hexToBytes(backup.salt);
    const iv: Uint8Array = this.hexToBytes(backup.iv);
    const ciphertext: Uint8Array = this.hexToBytes(backup.ciphertext);
    if (salt.length !== 16 || iv.length !== 12 || ciphertext.length < 16) {
      throw new Error('账号备份文件格式无效');
    }
    let payload: BackupPayload;
    try {
      const key: cryptoFramework.SymKey = await this.deriveBackupKey(password, salt);
      const cipher: cryptoFramework.Cipher = cryptoFramework.createCipher('AES256|GCM|NoPadding');
      const encoder: util.TextEncoder = new util.TextEncoder();
      const params: cryptoFramework.GcmParamsSpec = {
        algName: 'GCM',
        iv: { data: iv },
        aad: { data: encoder.encode(`${BACKUP_FORMAT}:${BACKUP_VERSION}`) },
        authTag: { data: ciphertext.slice(ciphertext.length - 16) }
      };
      await cipher.init(cryptoFramework.CryptoMode.DECRYPT_MODE, key, params);
      const decrypted: cryptoFramework.DataBlob = await cipher.doFinal({
        data: ciphertext.slice(0, ciphertext.length - 16)
      });
      const decoder: util.TextDecoder = new util.TextDecoder('utf-8');
      payload = JSON.parse(decoder.decodeToString(decrypted.data)) as BackupPayload;
    } catch (_) {
      throw new Error('备份口令错误或文件已损坏');
    }
    const imported: Account[] = this.validateBackupAccounts(payload);

    await this.writeQueue;
    const db: relationalStore.RdbStore = this.db;
    db.beginTransaction();
    try {
      await db.executeSql('DELETE FROM accounts');
      for (let i = 0; i < imported.length; i++) {
        const account: Account = imported[i];
        await db.executeSql(
          'INSERT INTO accounts (id, name, role, dept, phone, password) VALUES (?, ?, ?, ?, ?, ?)',
          [account.id, account.name, account.role, account.dept, account.phone, account.password]
        );
      }
      await db.executeSql('DELETE FROM user_session');
      db.commit();
    } catch (_) {
      db.rollBack();
      throw new Error('账号数据库写入失败，原有账号未更改');
    }
    this.accounts = imported;
    this.currentId = '';
    this.emit();
    return imported.length;
  }
}

export const userService: UserService = new UserService();
