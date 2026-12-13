import { Bell } from "lucide-react";
import { Button } from "@/components/ui/button";
import {
  Popover,
  PopoverContent,
  PopoverTrigger,
} from "@/components/ui/popover";
import { Badge } from "@/components/ui/badge";
import { ScrollArea } from "@/components/ui/scroll-area";
import { useNotifications } from "@/hooks/useNotifications";
import { usePushNotifications } from "@/hooks/usePushNotifications";
import { BellRing } from "lucide-react";
import { formatDistanceToNow } from "date-fns";
import { fr } from "date-fns/locale";

export const NotificationCenter = () => {
  const { notifications, unreadCount, markAsRead, markAllAsRead, openNotification } = useNotifications();
  const { isSupported, pushEnabled, isEnabling, enablePush, testNotificationSignal } = usePushNotifications();

  return (
    <Popover>
      <PopoverTrigger asChild>
        <Button variant="ghost" size="icon" className="relative text-amber-500 hover:text-amber-600 hover:bg-amber-500/10">
          <Bell className="h-5 w-5 fill-amber-500" />
          {unreadCount > 0 && (
            <Badge 
              className="absolute -top-1 -right-1 h-5 w-5 flex items-center justify-center p-0 text-xs"
              variant="destructive"
            >
              {unreadCount > 9 ? '9+' : unreadCount}
            </Badge>
          )}
        </Button>
      </PopoverTrigger>
      <PopoverContent className="z-[10000] w-[calc(100vw-1rem)] max-w-96 p-0" align="end">
        <div className="flex items-center justify-between p-4 border-b">
          <div className="min-w-0">
            <h3 className="font-semibold">Notifications</h3>
            {isSupported && !pushEnabled && <Button variant="outline" size="sm" className="mt-2 h-8 text-xs" disabled={isEnabling} onClick={() => void enablePush()}><BellRing className="mr-1.5 h-3.5 w-3.5" />{isEnabling ? "Activation…" : "Activer sur cet appareil"}</Button>}
            {pushEnabled && <p className="mt-1 text-xs text-muted-foreground">Alertes push activées sur cet appareil</p>}
            {isSupported && <div className="mt-2 flex flex-wrap gap-2">
              <Button variant="outline" size="sm" className="h-7 text-[11px]" onClick={() => void testNotificationSignal()}>Tester bip + vibreur</Button>
              <Button variant="outline" size="sm" className="h-7 text-[11px]" onClick={() => window.dispatchEvent(new Event("agricapital:test-call-ringtone"))}>Tester sonnerie d'appel</Button>
            </div>}
          </div>
          {unreadCount > 0 && (
            <Button 
              variant="ghost" 
              size="sm" 
              onClick={markAllAsRead}
              className="text-xs"
            >
              Tout marquer comme lu
            </Button>
          )}
        </div>
        <ScrollArea className="h-96">
          {notifications.length === 0 ? (
            <div className="p-8 text-center text-muted-foreground">
              Aucune notification
            </div>
          ) : (
            <div className="divide-y">
              {notifications.map((notification) => (
                <div
                  key={notification.id}
                  className={`p-4 hover:bg-muted/50 cursor-pointer transition-colors ${
                    !notification.read ? 'bg-primary/5' : ''
                  }`}
                  onClick={() => openNotification(notification)}
                >
                  <div className="flex items-start gap-3">
                    <div className={`mt-1 h-2 w-2 rounded-full ${!notification.read ? 'bg-primary' : 'bg-transparent'}`} />
                    <div className="flex-1 space-y-1">
                      <p className="text-sm font-medium leading-none">
                        {notification.title}
                      </p>
                      <p className="text-sm text-muted-foreground">
                        {notification.message}
                      </p>
                      <p className="text-xs text-muted-foreground">
                        {formatDistanceToNow(new Date(notification.created_at), {
                          addSuffix: true,
                          locale: fr
                        })}
                      </p>
                    </div>
                  </div>
                </div>
              ))}
            </div>
          )}
        </ScrollArea>
      </PopoverContent>
    </Popover>
  );
};
