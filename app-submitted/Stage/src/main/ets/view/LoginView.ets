/**
 * 登录页 —— 双演示账号（一线 + 主管）
 *
 * 文档"角色定义"：值班员/巡检员负责观测告警、认领工单、现场处置、巡检打卡；
 * 主管额外具备审核、配置、调度、审计、人员管理权限。
 * 密码统一 123456，点演示账号卡片自动填入。
 *
 * 归属：C
 */

import { userService, Role } from '../service/UserService';
import { pal, Theme } from '../common/Theme';
import { photoOf, ThemeIsDark } from '../common/PhotoBackdrop';

@Component
export struct LoginView {
  @StorageProp('themeVer') tv: number = 0;
  @State account: string = '';
  @State password: string = '';
  @State error: string = '';
  @State registerMode: boolean = false;
  @State registrationStep: string = 'role';
  @State registrationRole: Role = 'staff';
  @State registerAccount: string = '';
  @State registerPassword: string = '';
  @State registerConfirm: string = '';
  @State registrationName: string = '';

  private isDark(): boolean {
    const version: number = this.tv;
    return version >= 0 && ThemeIsDark();
  }

  private doLogin(): void {
    if (!userService.isReady()) {
      this.error = '本地用户数据库正在初始化，请稍后重试';
      return;
    }
    const acc = userService.login(this.account.trim(), this.password);
    if (acc === undefined) {
      this.error = '账号或密码不正确（演示密码 123456）';
      return;
    }
    this.error = '';
  }

  private openRegistration(): void {
    this.error = '';
    this.registerAccount = '';
    this.registerPassword = '';
    this.registerConfirm = '';
    this.registrationName = '';
    this.registrationStep = 'role';
    this.registerMode = true;
  }

  private selectRegistrationRole(role: Role): void {
    this.registrationRole = role;
    this.registrationStep = 'form';
    this.error = '';
  }

  private async doRegister(): Promise<void> {
    if (!userService.isReady()) {
      this.error = '本地用户数据库正在初始化，请稍后重试';
      return;
    }
    const account: string = this.registerAccount.trim();
    if (account.length === 0 || this.registerPassword.trim().length === 0 || this.registerConfirm.length === 0) {
      this.error = '请填写账号和两次密码';
      return;
    }
    if (this.registerPassword !== this.registerConfirm) {
      this.error = '两次输入的密码不一致';
      return;
    }
    this.registrationStep = 'name';
    this.error = '';
  }

  private async completeRegistration(): Promise<void> {
    if (!userService.isReady()) {
      this.error = '本地用户数据库正在初始化，请稍后重试';
      return;
    }
    const account: string = this.registerAccount.trim();
    const name: string = this.registrationName.trim();
    if (name.length === 0) {
      this.error = '请输入自己的姓名';
      return;
    }
    try {
      await userService.register(account, name, this.registerPassword, this.registrationRole);
      this.account = account;
      this.password = '';
      this.registerPassword = '';
      this.registerConfirm = '';
      this.registrationName = '';
      this.registerMode = false;
      this.registrationStep = 'role';
      this.error = '注册成功，请输入密码登录';
    } catch (err) {
      this.error = err instanceof Error ? err.message : '注册失败，请重试';
    }
  }

  @Builder
  accountCard(name: string, dept: string, role: string) {
    Column({ space: 3 }) {
      Row({ space: 6 }) {
        Text(name)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(pal().ink)
        Text(role)
          .fontSize(8)
          .fontColor(pal().blue)
          .backgroundColor(pal().blueSoft)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(6)
      }

      Text(dept)
        .fontSize(9)
        .fontColor(pal().muted)
        .width('100%')

      Text('点击填入账号')
        .fontSize(8)
        .fontColor(pal().faint)
        .width('100%')
    }
    .width('100%')
    .padding(11)
    .backgroundColor(pal().soft)
    .borderRadius(12)
    .border({ width: 1, color: pal().line })
    .onClick(() => {
      this.account = name;
      this.password = '123456';
      this.error = '';
    })
  }

  build() {
    Column() {
      Stack({ alignContent: Alignment.BottomStart }) {
        Image(photoOf('campus'))
          .width('100%')
          .height(190)
          .objectFit(ImageFit.Cover)
          .opacity(this.isDark() ? 0.38 : 1)

        Column()
          .width('100%')
          .height(190)
          .linearGradient({
            angle: 180,
            colors: this.isDark()
              ? [['rgba(0,0,0,0.18)', 0.0], ['rgba(0,0,0,0.76)', 0.72], [pal().paper, 1.0]]
              : [['rgba(255,255,255,0.30)', 0.0], ['rgba(255,255,255,0.86)', 0.72], [pal().paper, 1.0]]
          })

        Column({ space: 4 }) {
          Text('建筑体检中心')
            .fontSize(26)
            .fontWeight(FontWeight.Bold)
            .fontColor(pal().ink)
          Text('校园建筑健康状态监测与预警系统')
            .fontSize(11)
            .fontColor(pal().muted)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 22, bottom: 18 })
      }
      .width('100%')
      .height(190)

      Scroll() {
        Column({ space: 14 }) {
          Column({ space: 10 }) {
            if (!this.registerMode) {
              Column({ space: 6 }) {
                TextInput({ placeholder: '账号（姓名或工号）', text: this.account })
                  .fontSize(13)
                  .fontColor(pal().text)
                  .placeholderColor(pal().muted)
                  .height(44)
                  .backgroundColor(pal().soft)
                  .onChange((v: string) => {
                    this.account = v;
                  })
                TextInput({ placeholder: '密码', text: this.password })
                  .fontSize(13)
                  .fontColor(pal().text)
                  .placeholderColor(pal().muted)
                  .height(44)
                  .type(InputType.Password)
                  .backgroundColor(pal().soft)
                  .onChange((v: string) => {
                    this.password = v;
                  })
              }
              .width('100%')
            } else if (this.registrationStep === 'role') {
              Column({ space: 8 }) {
                Text('选择注册身份')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(pal().ink)
                  .width('100%')
                Text('请选择与你的工作职责相符的账号类型')
                  .fontSize(10)
                  .fontColor(pal().muted)
                  .width('100%')

                Column({ space: 6 }) {
                  Text('员工')
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(pal().ink)
                    .width('100%')
                  Text('日常监测、巡检和工单处理')
                    .fontSize(10)
                    .fontColor(pal().muted)
                    .width('100%')
                }
                .width('100%')
                .padding(12)
                .backgroundColor(pal().soft)
                .borderRadius(12)
                .border({ width: 1, color: pal().line })
                .onClick(() => this.selectRegistrationRole('staff'))

                Column({ space: 6 }) {
                  Text('主管')
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(pal().purple)
                    .width('100%')
                  Text('额外拥有审核、人员管理和系统配置权限')
                    .fontSize(10)
                    .fontColor(pal().muted)
                    .width('100%')
                }
                .width('100%')
                .padding(12)
                .backgroundColor(pal().purpleSoft)
                .borderRadius(12)
                .border({ width: 1, color: pal().line })
                .onClick(() => this.selectRegistrationRole('supervisor'))

                Text('返回登录')
                  .fontSize(11)
                  .fontColor(pal().blue)
                  .width('100%')
                  .textAlign(TextAlign.Center)
                  .onClick(() => {
                    this.registerMode = false;
                    this.error = '';
                  })
              }
              .width('100%')
            } else if (this.registrationStep === 'form') {
              Column({ space: 6 }) {
                Text(this.registrationRole === 'supervisor' ? '主管账号注册' : '员工账号注册')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.registrationRole === 'supervisor' ? pal().purple : pal().ink)
                  .width('100%')
                TextInput({ placeholder: '账号', text: this.registerAccount })
                  .fontSize(13)
                  .fontColor(pal().text)
                  .placeholderColor(pal().muted)
                  .height(44)
                  .backgroundColor(pal().soft)
                  .onChange((v: string) => {
                    this.registerAccount = v;
                  })
                TextInput({ placeholder: '初始密码', text: this.registerPassword })
                  .fontSize(13)
                  .fontColor(pal().text)
                  .placeholderColor(pal().muted)
                  .height(44)
                  .type(InputType.Password)
                  .backgroundColor(pal().soft)
                  .onChange((v: string) => {
                    this.registerPassword = v;
                  })
                TextInput({ placeholder: '验证密码', text: this.registerConfirm })
                  .fontSize(13)
                  .fontColor(pal().text)
                  .placeholderColor(pal().muted)
                  .height(44)
                  .type(InputType.Password)
                  .backgroundColor(pal().soft)
                  .onChange((v: string) => {
                    this.registerConfirm = v;
                  })
              }
              .width('100%')
            } else {
              Column({ space: 8 }) {
                Text('填写个人姓名')
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(pal().ink)
                  .width('100%')
                Text('请输入你的真实姓名，完成后将返回登录界面')
                  .fontSize(10)
                  .fontColor(pal().muted)
                  .width('100%')
                TextInput({ placeholder: '姓名', text: this.registrationName })
                  .fontSize(13)
                  .fontColor(pal().text)
                  .placeholderColor(pal().muted)
                  .height(44)
                  .backgroundColor(pal().soft)
                  .onChange((v: string) => {
                    this.registrationName = v;
                  })
              }
              .width('100%')
            }

            if (this.error.length > 0) {
              Text(this.error)
                .fontSize(10)
                .fontColor(this.error === '注册成功，请输入密码登录' ? pal().mint : pal().red)
                .width('100%')
            }

            if (!this.registerMode || this.registrationStep !== 'role') {
              Button(!this.registerMode ? '登 录' : (this.registrationStep === 'name' ? '完成注册' : '注 册'))
                .width('100%')
                .height(44)
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(Color.White)
                .backgroundColor(pal().mint)
                .borderRadius(12)
                .onClick(() => {
                  if (this.registerMode && this.registrationStep === 'name') {
                    this.completeRegistration();
                  } else if (this.registerMode) {
                    this.doRegister();
                  } else {
                    this.doLogin();
                  }
                })

              Text(!this.registerMode ? '注册' :
                (this.registrationStep === 'name' ? '返回账号注册' : '返回身份选择'))
                .fontSize(11)
                .fontColor(pal().blue)
                .width('100%')
                .textAlign(TextAlign.Center)
                .onClick(() => {
                  if (this.registerMode) {
                    this.registrationStep = this.registrationStep === 'name' ? 'form' : 'role';
                    this.error = '';
                  } else {
                    this.openRegistration();
                  }
                })
            }
          }
          .width('100%')
          .padding(16)
          .backgroundColor(pal().card)
          .borderRadius(16)
          .border({ width: 1, color: pal().line })

          if (!this.registerMode) {
            Column({ space: 8 }) {
              Text('演示账号')
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(pal().ink3)
                .width('100%')

              this.accountCard('陈晨', '运维值班组 · 观测告警 / 认领工单 / 现场处置', '值班员')
              this.accountCard('王峰', '巡检班 · 巡检打卡 / 现场复核 / 处置协助', '巡检员')
              this.accountCard('李工', '运维部 · 审核归档 / 优先级 / 阈值配置 / 审计', '主管')
            }
            .width('100%')
            .padding(14)
            .backgroundColor(pal().card)
            .borderRadius(16)
            .border({ width: 1, color: pal().line })

            Text('统一演示密码 123456 · 主管账号可体验审核与配置权限')
              .fontSize(9)
              .fontColor(pal().faint)
              .width('100%')
              .textAlign(TextAlign.Center)
          }
        }
        .width('100%')
        .padding({ left: 18, right: 18, bottom: 24 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .opacity(this.tv >= 0 ? 1 : 1)  // 读 tv 建立 themeVer 依赖
  }
}
