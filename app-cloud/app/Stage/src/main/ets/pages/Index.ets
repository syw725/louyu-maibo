/**
 * App 主容器 —— 登录门 + 三 Tab（监测 / 待办 / 我的）
 *
 * 页面框架与功能显隐按《建筑安全监测APP 页面功能板块》文档执行：
 *  - 未登录 → 登录页（双演示账号：值班员/巡检员 + 主管）
 *  - 二级页面（测点详情 / 工单详情 / 消息中心）采用页面内视图切换
 *  - 待办 Tab 角标 = 紧急未闭环工单数
 *
 * 归属：C
 */

import { MonitorView } from '../view/MonitorView';
import { TodoView } from '../view/TodoView';
import { StatsView } from '../view/StatsView';
import { ProfileView } from '../view/ProfileView';
import { PointView } from '../view/PointView';
import { OrderDetailPanel } from '../view/OrderDetailPanel';
import { MessagePanel } from '../view/MessagePanel';
import { LoginView } from '../view/LoginView';
import { orderService } from '../service/OrderService';
import { userService } from '../service/UserService';
import { messageService } from '../service/MessageService';
import { patrolService } from '../service/PatrolService';
import { settingsService } from '../service/SettingsService';
import { pal, Pal } from '../common/Theme';
import { PhotoBackdrop } from '../common/PhotoBackdrop';
import { TabGlyph } from '../common/TabIcon';

@Entry
@Component
struct Index {
  @State activeTab: number = 0;
  @State monitorLoaded: boolean = true;
  @State todoLoaded: boolean = false;
  @State statsLoaded: boolean = false;
  @State profileLoaded: boolean = false;
  @State monitorLocationDetail: boolean = false;
  @State monitorSearchText: string = '';
  @State monitorFilterBuilding: string = '';
  @State monitorFilterFloor: number = 0;
  @State monitorFilterType: string = '';
  @State monitorFilterStatus: string = '';
  @State monitorGroup: string = 'all';
  @State monitorStatsFilter: string = '';
  @State monitorViewMode: string = 'building';
  @State view: string = 'main';       // main / point / order / messages
  @State pointReturnView: string = 'main';
  @State pointId: string = '';
  @State orderId: string = '';
  @State urgent: number = 0;
  @State loggedIn: boolean = false;
  @StorageProp('themeVer') tv: number = 0;
  private orderHandle: number = -1;
  private userHandle: number = -1;
  private tabsController: TabsController = new TabsController();

  private themePal(): Pal {
    const version: number = this.tv;
    return version >= 0 ? pal() : new Pal();
  }

  aboutToAppear(): void {
    const ctx = this.getUIContext().getHostContext();
    if (ctx !== undefined && ctx !== null) {
      settingsService.init(ctx);
      userService.init(ctx);
      messageService.init(ctx);
      patrolService.init(ctx);//巡回
      orderService.init(ctx);//工单
    }
    this.loggedIn = userService.isLoggedIn();
    this.userHandle = userService.subscribe(() => {
      this.loggedIn = userService.isLoggedIn();
      if (!this.loggedIn) {
        this.view = 'main';
        this.activeTab = 0;
        this.tabsController.changeIndex(0);
      }
    });
    this.orderHandle = orderService.subscribe(() => {
      this.urgent = orderService.urgentOpenCount();
    });
  }

  aboutToDisappear(): void {
    orderService.unsubscribe(this.orderHandle);
    userService.unsubscribe(this.userHandle);
  }

  onBackPress(): boolean {
    if (this.view === 'order' || this.view === 'messages') {
      this.view = 'main';
      return true;
    }
    if (this.view === 'point') {
      this.view = this.pointReturnView;
      return true;
    }
    return false;
  }

  private goTab(index: number): void {
    this.loadTab(index);
    this.activeTab = index;
    this.tabsController.changeIndex(index);
  }

  private loadTab(index: number): void {
    if (index === 0) {
      this.monitorLoaded = true;
    } else if (index === 1) {
      this.todoLoaded = true;
    } else if (index === 2) {
      this.statsLoaded = true;
    } else if (index === 3) {
      this.profileLoaded = true;
    }
  }

  private bgKind(): string {
    if (this.view === 'point') {
      return 'teaching';
    }
    if (this.view === 'order' || this.view === 'messages') {
      return 'library2';
    }
    if (this.activeTab === 0) {
      return 'campus';
    }
    if (this.activeTab === 1) {
      return 'teaching';
    }
    if (this.activeTab === 2) {
      return 'campus2';
    }
    return 'library2';
  }

  @Builder
  tabItem(title: string, index: number, kind: string) {
    Column({ space: 3 }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        Stack() {
          Column()
            .width(26)
            .height(26)
            .borderRadius(9)
            .backgroundColor(this.activeTab === index ? this.themePal().mint : this.themePal().soft)
          TabGlyph({
            kind: kind,
            tint: this.activeTab === index && kind === 'monitor' ? '#8A959E' :
              (this.activeTab === index ? '#FFFFFF' : this.themePal().faint)
          })
        }
        .width(26)
        .height(26)

        if (index === 1 && this.urgent > 0) {
          Text(`${this.urgent}`)
            .fontSize(8)
            .fontColor(Color.White)
            .backgroundColor(this.themePal().red)
            .width(15)
            .height(15)
            .borderRadius(8)
            .textAlign(TextAlign.Center)
            .margin({ top: -5, right: -6 })
        }
      }
      .width(28)
      .height(26)

      Text(title)
        .fontSize(9)
        .fontColor(this.activeTab === index ? this.themePal().ink : this.themePal().muted)
        .fontWeight(this.activeTab === index ? FontWeight.Medium : FontWeight.Normal)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  mainTabs() {
    Tabs({ barPosition: BarPosition.End, index: this.activeTab, controller: this.tabsController }) {
      TabContent() {
        if (this.monitorLoaded) {
          MonitorView({
            active: this.activeTab === 0,
            themeVersion: this.tv,
            locationDetail: $monitorLocationDetail,
            searchText: $monitorSearchText,
            filterBuilding: $monitorFilterBuilding,
            filterFloor: $monitorFilterFloor,
            filterType: $monitorFilterType,
            filterStatus: $monitorFilterStatus,
            group: $monitorGroup,
            statsFilter: $monitorStatsFilter,
            viewMode: $monitorViewMode,
            onOpenPoint: (id: string) => {
              this.pointId = id;
              this.pointReturnView = this.view;
              this.view = 'point';
            },
            onGoTodo: () => {
              this.goTab(1);
            }
          })
        }
      }
      .tabBar(this.tabItem('监测', 0, 'monitor'))

      TabContent() {
        if (this.todoLoaded) {
          TodoView({
            active: this.activeTab === 1,
            themeVersion: this.tv,
            onOpenOrder: (id: string) => {
              this.orderId = id;
              this.view = 'order';
            },
            onOpenMessages: () => {
              this.view = 'messages';
            }
          })
        }
      }
      .tabBar(this.tabItem('待办', 1, 'alarm'))

      TabContent() {
        if (this.statsLoaded) {
          StatsView({
            active: this.activeTab === 2,
            themeVersion: this.tv
          })
        }
      }
      .tabBar(this.tabItem('统计', 2, 'stats'))

      TabContent() {
        if (this.profileLoaded) {
          ProfileView({
            active: this.activeTab === 3,
            themeVersion: this.tv,
            onLogout: () => {
              userService.logout();
            },
            onOpenOrder: (id: string) => {
              this.orderId = id;
              this.view = 'order';
            }
          })
        }
      }
      .tabBar(this.tabItem('我的', 3, 'profile'))
    }
    .width('100%')
    .height('100%')
    .barHeight(60)
    .barMode(BarMode.Fixed)
    .barBackgroundColor(this.tv >= 0 ? this.themePal().card : this.themePal().card)
    .backgroundColor(Color.Transparent)
    .scrollable(false)
    .onChange((index: number) => {
      this.loadTab(index);
      this.activeTab = index;
    })
  }

  build() {
    Stack() {
      PhotoBackdrop({ kind: this.view === 'main' ? 'campus' : this.bgKind() })

      Column() {
        if (!this.loggedIn) {
          LoginView()
        } else {
          Stack() {
            this.mainTabs()

            if (this.view === 'point') {
              PointView({
                pointId: this.pointId,
                onBack: () => {
                  this.view = this.pointReturnView;
                },
                onGoTodo: () => {
                  this.view = 'main';
                  this.goTab(1);
                },
                onOpenOrder: (id: string) => {
                  this.orderId = id;
                  this.view = 'order';
                }
              })
            } else if (this.view === 'order') {
              OrderDetailPanel({
                orderId: this.orderId,
                onBack: () => {
                  this.view = 'main';
                },
                onOpenPoint: (id: string) => {
                  this.pointId = id;
                  this.pointReturnView = this.view;
                  this.view = 'point';
                }
              })
            } else if (this.view === 'messages') {
              MessagePanel({
                onBack: () => {
                  this.view = 'main';
                },
                onOpenOrder: (id: string) => {
                  this.orderId = id;
                  this.view = 'order';
                }
              })
            }
          }
          .width('100%')
          .height('100%')
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.themePal().paper)
  }
}
